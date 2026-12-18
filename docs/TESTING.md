# Testing / QA

## Linux — validated 2026-11-01 (on an internal Ubuntu 24.04 host)

A full QA pass on a clean machine. All green.

### Clean one-command install
`./install.sh` from a wiped `$PI_AGENT_HOME`, all 9 stages end to end:

```
preflight (skips apt when deps present) → node 22.23.4 → fetch (plugins +
settings-patch sha256 verified) → piweb (built from source, Omnigent/Paseo
routes compiled, CJK patch applied) → clis (claude 2.1.296 + codex 0.162.1) →
paseo (@getpaseo/cli 0.11.2) → omnigent (uv venv, 0.16.0 when this was written) → wire (settings.json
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
- **Windows (WSL2)** reuses this exact Linux path; pending a test target.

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

   *Since 0.2.19 the script knows omnigent 0.16.0 and 0.23.0* (docs/OPERATIONS-GOTCHAS.md section 21): the
   paragraph above is the 0.16.0 case. 0.23.0 lists the declared providers that have an `apiKey` itself, so
   the patch only adds what Pi reports for providers declared without one.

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
| `tests/pi-web-preview-live.mjs` (new; by hand, and since 0.2.18 in `release.yml` on every tree it packages) | the real Next server, started through the real `pi-web-start.sh` on a private copy of an unpacked asset: with a password the published id answers 401 (no header 401, random id 401, the id the files hold now 200, the previous start's id 401); with no password and `Host: untrusted.invalid` 403, 200 with the id the files hold now; the tree itself is unchanged; no process is left. Prints status codes and booleans only | 25 passed, 0 failed | 15 passed, 10 failed (the published id answers 200 in both modes) |
| `tests/cli-wrappers.sh`, `tests/model-options-hook.sh` (their fake installs now carry the helper and a fake `.next`, because the real start script needs both) | as before | 19 passed, 0 failed · 26 passed, 0 failed | 19 · 26, all passed |

Mutation check on the first two suites: each of eight required mutants (skip the props file, skip the manifest, different values in the two files, drop 0600, exit 0 on failure, print a secret, the start script ignoring a failing helper, the start script not calling the helper) and nineteen more is killed by at least one test.

Not run: any macOS tree or macOS shell (`tests/session-home-macos.sh` was adapted to the new start script but needs a Mac); the linux-arm64 and macOS assets of the release; the Omnigent plugin's real launcher shim (the tests use a stand-in that runs the same `pi-web.js`); the genuine Ubuntu acceptance workflow.

## Antigravity candidate: the Omnigent first-run patch and the managed `agy` wrapper — 2026-12-08 (Linux x86_64, Python 3.12.3, bash 5.2.21 and a Linux-built GNU bash 3.2.0)

Omnigent's own Antigravity engine seeds every conversation's isolated Gemini dir from the user's real onboarding marker, so a first run that stopped early makes agy open its wizard in every conversation ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 24, which also says plainly what the patch means for the user's Terms of Service & Data Use screen). The managed `agy` wrapper keeps its own path as argv[0] so that Omnigent finds the process it launched (section 25). Both suites are hermetic (temporary directories; no `agy`, no network; the only thing written outside them is Python's bytecode cache for the two fixture excerpts, git-ignored `tests/fixtures/__pycache__/`) and both run in CI (`deployment-ci`, next to `cli-wrappers.sh`).

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-agy-onboarding-patch.sh` (new, in CI) | **A** the patch applies to excerpts of both validated releases (`tests/fixtures/agy-bridge-0.16.0-excerpt.py`, `agy-bridge-0.24.0-excerpt.py`), is idempotent, keeps the pristine file · **B** the patched function: a complete real marker is copied byte for byte, every other case (absent, all flags false, not JSON, a list, a string flag, empty, deeply nested, a directory, a FIFO that must not block) gets the synthetic marker; the unpatched function is the control that shows the bug · **C** the guards (version gate, anchor, unparsable and non-UTF-8 input, scope, read-only install, `--strict`); names planted beside the file (the old fixed temporary name, a dangling `bridge.py.orig` symlink) are not written through; the file's mode survives a strict umask; no temporary file is left; four concurrent runs, 16 rounds, with a reader that must never see a partial file · **D** the start-script block under `set -euo pipefail`, and the `install.sh` wire loop · **E** the installed omnigent's pristine `bridge.py.orig` when there is one (else its `bridge.py`) · **F** a file written by the first version of the script (`tests/fixtures/agy-bridge-0.16.0-excerpt.patched-first-helper.py`, a historical input: the first script's exact output, whose docstring wording is superseded by [OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 24; keep its bytes) counts as already patched and is left alone, and the documented refresh (restore `bridge.py.orig` through a new file, run the script again) is byte-identical to a fresh patch | 65 passed, 0 failed (68 where an omnigent is installed); also under GNU bash 3.2.0; about 6 s |
| `tests/agy-wrapper-argv0.sh` (new, in CI) | the wrapper's own path is argv[0] and `pgrep -f bin/agy` finds the process, with its argument kept and its name still `agy`; the old way of starting the binary is the control that `pgrep` does not see; exit status, the HOME refusal and the SHA-256 guard are unchanged | 10 passed, 0 failed; also under GNU bash 3.2.0 |

Mutation check on the first suite: the first version of the script (shared temporary name, check-then-copy backup, narrow read errors, no regular-file guard in the helper) fails 13 of its checks; a helper without the regular-file guard fails 3 and one with the narrow `except` fails 3; against the first version the concurrency check failed in 6 of 6 runs at 16 rounds (it depends on timing, the other checks do not). The wrapper suite fails 2 of its checks against a wrapper that ends in `exec "$BIN" "$@"`.

Not run: macOS (the wrapper was deployed to a Mac whose `/bin/bash` is 3.2.57 and ran there, but these suites were not); a real Omnigent host or a real `agy` (nothing in them needs one, and where agy records the data-use choice was not checked).

## agy and its own updater — 2026-12-15 (Linux x86_64, bash 5.2.21)

agy replaces its own pinned file when it can write the directory that holds it, and the wrapper then refuses the result ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 26, which also has the measurements on the real binary). `tests/antigravity-installer.sh` runs the real `stage_antigravity` on an offline archive whose `agy` is a stand-in that follows those measurements: at launch it replaces itself when the directory is writable, unless `AGY_CLI_DISABLE_AUTO_UPDATE` is exactly `true`; `update` ignores the variable.

| what it pins | how |
|---|---|
| the release directory is 0555 after an install, after a second install over a directory that was left writable, and for the repair copy made after drift | mode read back each time; the version pointer does not move when the pinned file is already right |
| the read-only directory alone is enough | the binary started directly, without the wrapper and without the variable, and `agy update` through the wrapper: file and receipt still agree, nothing left beside them |
| the wrapper's variable alone stops the update at launch | the directory made writable again, one launch; a caller's own `AGY_CLI_DISABLE_AUTO_UPDATE=1` is overridden |
| the stand-in really does replace itself | control with neither protection: the file changes |

The suite fails on the previous source, with only the wrapper changed, and with only the installer changed. The cases that depend on directory permissions are skipped for root, which ignores them. On macOS the full installer job (`tests/macos-installer.mjs`) runs `agy update` on the real pinned binary and requires it to fail with the file unchanged.


## Plugin patches follow the plugin pin — 0.2.19

The four install-time plugin patches (`rootfs/bin/omnigent-plugin-darwin-patch.mjs`, `-host-name-guard-`, `-model-options-hook-` and `-session-home-patch.mjs`) each carry the plugin versions they were validated against. For any other version they print `SKIPPING` and exit 0, so that a plugin the kit has not seen never breaks an installation. For a build that is the wrong default: pin a new plugin in `lib/pins.sh`, forget one of the four lists, and the plugin ships without that patch (the macOS `flock` and constraints edits, the host-name guard, the session HOME, the model-options hook) while most of the suites still pass. A second run "changes nothing" just as well when the first run did nothing, and `native-maintenance-consumers.test.py` named its own archive and never looked at the pin.

`tests/plugin-patch-coverage.mjs` closes that. It reads the two lists from the scripts' own source and checks, for the pinned plugin and for every `candidate-packages/woowtech-pi-omnigent-plugin-*.tgz`:

- the pinned archive is vendored, has the sha256 that `lib/pins.sh` pins and says the pinned version in its `package.json`, and the plugin installs the Omnigent that `PIN_OMNIGENT_VERSION` pins
- each script lists the version in `EXPECTED_VERSIONS` (the pinned one also in `MAINTENANCE_AWARE_VERSIONS`), and the four lists agree with each other
- each script, run alone on a fresh copy of the pinned plugin, exits 0 without `SKIPPING` or `WARN:`, writes the markers it owns, leaves valid JavaScript, and a second run changes nothing. Without `--pinned-only` the four scripts do the same, twice, on every older vendored archive: adding a plugin must not break the older ones.

It prints `ok` / `no` lines and `SUMMARY passed=N failed=M skipped=0`, and exits 1 on any `no`. `model-options-hook.sh`, `resume-no-proc.sh` and `intel-mac.sh` run it as their section 0 (through `tests/plugin-patch-coverage.sh`), `host-name.sh` runs it as a suite of its own, and `native-maintenance-consumers.test.py` runs it in full and takes its archive, sha256 and version from `lib/pins.sh` instead of naming one. So a pin bump that leaves one list behind fails all five, each time with the name of the script and the version. `tests/macos-installer.mjs` (macOS only, not part of this change) checks the darwin patch's markers in the installed plugin, and that the model-options hook has patched the Omnigent that the plugin installs.

Also changed for a plugin that installs Omnigent 0.23.0, such as 0.3.45: the stand-in Omnigent of `model-options-hook.sh`, `intel-mac.sh` and the consumers fixtures reports the pinned version (a fixed `0.16.0` is a drifted Omnigent to that plugin), and the fixtures pass the plugin's `inUse` and `diskLow` options, which older plugins ignore, so that no real `/proc` scan or `statfs` decides a result. The guard receipt of the consumers fixtures takes its core version and audited sha256 from the plugin's own `src/native-maintenance/source-lock.json`. `model-options-hook.sh` has new cases for a managed Omnigent of another version: replaced once with `--force` in copy mode, then both Python patches, then the guard (also for darwin on x64, with `--constraints`, against the stand-in uv); left pending, with nothing replaced or patched, while a process runs from it or the disk is nearly full. For a plugin without `src/upgrade.mjs` the same case asserts that nothing is touched.

```sh
node tests/plugin-patch-coverage.mjs                 # everything, including the older vendored archives
node tests/plugin-patch-coverage.mjs --pinned-only   # what the shell suites run
```

## Omnigent on a new installation — 2026-12-16 (Linux x86_64, bash 5.2.21 and 3.2.0)

Up to 0.2.17 the Omnigent plugin never installed its own Omnigent on a machine that got Pi Agent for the first time, and Omnigent could not be connected there ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 27).

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-fresh-install.sh` (new, in CI) | the real omnigent stage, the real plugin and the real lookup of Agent Connect, with a stand-in for uv and an install root with a space and a quote: the commands in the installer's venv hand over to the plugin's copy with the same arguments and exit status, and fail with the next step while there is none; the plugin installs its own copy, has that one checked, and installs nothing the second time; Agent Connect finds the same Python as before. Control: with the command that uv writes, the plugin installs nothing and has the installer's copy checked | 16 passed; 13 of them fail with the stage of 0.2.17 |
| `tests/model-options-hook.sh` | both Omnigent patches run right after the plugin has installed its Omnigent and before it looks at the result; when one of them is missing, fails or cannot start, the other one runs and the installation goes on. Where uv fails in what an interrupted installation has left, or writes a command that the guard would refuse, the plugin has it built anew, once, and otherwise calls uv as before | 43 passed |
| `tests/native-maintenance-consumers.test.py` | the same order in front of the plugin's guard; for an old plugin that one block, and since 0.2.19 the comment of the uv-constraints edit, are the only differences from what the older scripts leave | 7 passed |
| `tests/test_owned_native_acceptance.py` | the Ubuntu acceptance stops unless the plugin has installed its own Omnigent, accepts it, and both patches are in it; it refuses a private folder whose path is too long for uv | 2 of the 46 |
| `tests/macos-installer.mjs` (macOS job, both architectures) | the same with the real Omnigent on a Mac: no working `omnigent` command before, one that the plugin accepts after `pi-omnigent install-dependencies`, and again after the installation was reduced to what an interrupted one leaves | in the macOS job |

52 deliberately broken copies of the stage, of the plugin overlay and of the acceptance step each fail at least one of these suites, and an unchanged copy passes.

By hand on an Ubuntu 24.04 laptop, with the real uv 0.12.10, the real Omnigent and the plugin's real guard:

| what was done | result |
|---|---|
| the public 0.2.17 into an empty folder as the README says, but without the service stage, then this version over it | 0.2.17: `DEPENDENCIES_MISSING` (`unsafe-source-file`) before and after a start of Pi Web, and after `repair --update`. This version: installed in 72 seconds; 44 seconds after the start of Pi Web the plugin had its own copy with both patches, accepted by the guard (`needs-login`); a skill and a session that were there before are unchanged |
| this version into an empty folder, the same way; then `pi-omnigent repair`, then two starts of Pi Web | before: `omnigent` exits with 69 and `pi-omnigent status` has no `issue`. After `repair` (51 seconds): the plugin's own copy with both patches, `needs-setup`. After each start: `needs-login`, nothing installed again |
| everything killed while the plugin was installing its Omnigent, at 8 moments of the download and at 16 points of the copying; then the installation asked for again | 20 of the 24 stops left an unfinished installation; all 20 ended with a copy that the guard accepts. At the other 4 the installation had already finished |
| the same with the plugin's own call of uv alone, to see what the overlay is for | stopped during the download: refused by the guard in 3 of 4 cases. Stopped while copying: the next installation failed in 8 of 8 cases, and in one of them every later one |
| `pi-omnigent install-dependencies` typed 10 seconds after a start of Pi Web, while that was still installing, on a machine where no installation had been interrupted | both end with the accepted copy. With `--force` every time, both failed |
| the same after an interrupted installation, with real uv, the real plugin and a stand-in for Omnigent (seventh and eighth AI reviews) | both take the forced path. Seventh review, with the plugin's guard replaced by a stub: over 60 rounds both ended well in 2; with a stand-in that installs in about 15 seconds, 10 of 14 rounds left a half removed environment while one of the two had reported success. Eighth review, with the real guard and a stand-in that it accepts: 37 of 41 rounds left a half removed environment, and in none of them did either call report success; in the other 4 the environment was fine. Not run with the real Omnigent. `docs/OPERATIONS-GOTCHAS.md` section 27 says to use `repair` |
| `pi-omnigent repair` typed at the same moment | `OPERATION_BUSY`, and Pi Web goes on |

## 0.2.19 infra: the Omnigent pin and lock, `pi-agent doctor`, the disk check — 2026-12-17 (Linux x86_64, bash 5.2.21, Node 22.23.4, Python 3.12.3, uv 0.12.10)

Written and run by AI agents; no person has read the code or these results. Only the parts of 0.2.19 that move the Omnigent pin and make the install safer are here; the patches of the other changes of this release have their own tests.

| suite | what it pins | result |
|---|---|---|
| `tests/omnigent-pin-consistency.sh` (new, in CI) | one Omnigent release in `lib/pins.sh`, in the lock (`omnigent`, `omnigent-client`, `omnigent-ui-sdk`), in the pinned plugin's own pin and in the plugin's maintenance guard (`MAINTENANCE_CORE_VERSION` or the older comparison, and `source-lock.json`) | 5 passed, 2 failed while the bundled plugin is the 0.16.0 build, on purpose (the plugin's pin and its guard); 7 passed on a scratch copy that pins plugin 0.3.45-antigravity.0 |
| `node --test tests/pi-agent-doctor.test.mjs` (new, in CI) | every verdict of `pi-agent doctor` on stand-in folders and processes; a planted token, error text, environment variable and command-line argument never reach the output; a file-system spy shows `tool_relay.json` is never opened; a FIFO in its place does not hang the check; the host search against a planted `/proc` (`PI_AGENT_DOCTOR_PROC_ROOT`, test only: no `/proc` at all as on a Mac, an empty one, one with hosts), and on a Mac the real no-`/proc` branch | 32 passed on Linux (25 before the planted `/proc`; the test of the real branch is skipped on Linux and runs only on macOS, where the macOS job now runs this file, not yet run there) |
| `bash tests/disk-preflight.sh` (new, in CI) | the sizes `install.sh` asks for per stage and per state, `PI_AGENT_MIN_FREE_MB` (a number, `0`, nonsense), a `df` that fails, and that a refusal changes nothing (the Antigravity marker is written and removed only after the check); a stand-in `df` is put in front of the real one and no stage is run; in the section that runs the real `install.sh` every program a stage would use (`curl`, `wget`, `git`, `npm`, `npx`, `uv`, `node`, `tar`, `sudo`, `apt-get`, `dnf`, `brew`) is a failing stand-in first on the `PATH`, so a check that stopped refusing ends in a FAIL that names the call and not in a download or a build | 68 passed (66 before the stand-ins); in CI, and on the macOS runners (not yet run there; also run here under a Linux-built GNU bash 3.2.0, 68 passed) |
| `tests/model-options-hook.sh` | the hook patch's uv-constraints edit and disk hint, byte for byte the darwin patch's edit, in either order; the doctor is installed by the wire stage | 57 passed (43 at 0.2.18) |
| `tests/intel-mac.sh` | the constraints now on every platform; the lock resolves with uv 0.12.10 | 26 passed with `PA_TEST_OFFLINE=1`; 32 passed with network and the real uv (section E needs an Intel Mac and was skipped) |
| `tests/native-maintenance-consumers.test.py` | the patches in front of the plugin's guard | 7 passed |
| `tests/host-name.sh`, `tests/resume-no-proc.sh`, `tests/installer-rerun.sh`, `tests/omnigent-fresh-install.sh` | they no longer name 0.16.0 where they need the pinned release | OK; 12 passed; 16 passed; 16 passed |
| `tests/test_owned_native_acceptance.py`, `tests/test_owned_ci_authority.py`, `tests/test_owned_process_custody.py` | the frozen installer inputs and the component source | red from the first commit of this release that changes a frozen file (`VERSION`, `install.sh`, `lib/`, `rootfs/bin/`, the lock, the workflows, this page) until the pin chain is recomputed with the release tools, which is the last commit of the series |

Run one at a time, under `umask 022` (the machine's own `umask 002` fails the owned suites on an unchanged tree) and with `PA_TEST_OFFLINE=1` except where it says network. Not run: `tests/macos-installer.mjs` and the macOS workflow (no Mac), Windows and WSL2, the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need network and `npm ci`), and every real host.

By hand, with the real uv 0.12.10:

| what was done | result |
|---|---|
| the lock resolved again for Omnigent 0.23.0 with the old lock's pins as constraints, for x86_64-manylinux_2_36, aarch64-manylinux_2_36 and aarch64-apple-darwin | x86_64 and aarch64 Linux: 94 packages, the same pins and hashes; they differ from the 0.16.0 lock in four pins (`omnigent`, `omnigent-client`, `omnigent-ui-sdk`, `certifi`); Apple silicon: the same pins, 92 packages (no `jeepney`, `secretstorage`); the new hashes match what PyPI lists; the Intel pins are unchanged |
| `uv tool install --force` over an existing tool environment, with tiny local wheels | the old environment is removed before the new one is built, so replacing one release by another adds only to uv's cache: the disk check allows 150 MiB for that and 1200 MiB for a first install |
| a fresh full install, as the check adds it up | 6249 MiB with Antigravity (5993 for the stages and 256 as margin), 5616 MiB without (the plan of that day; the plan was changed twice afterwards, see the integration section at the end: a fresh install is 5769 MiB with Antigravity and 5136 MiB without, an update over 0.2.18 4033 MiB); a re-run over an installation with a source-built Pi Web 2059 MiB, with a prebuilt Pi Web 1472 MiB. These are estimates from sizes measured on this machine, not a measurement of a whole install |
| the scratch copies of this branch with the plugin build 0.3.45-antigravity.0 pinned in `lib/pins.sh`, and `0.3.45-antigravity.0` added by hand to the version lists of the four plugin patch scripts | the three edits of the hook patch apply to its `src/installer.mjs`, which still parses; `tests/omnigent-pin-consistency.sh` 7 passed, `tests/model-options-hook.sh` 57 passed, `tests/intel-mac.sh` 26 passed (offline), `tests/native-maintenance-consumers.test.py` 7 passed, `tests/host-name.sh` OK, `tests/resume-no-proc.sh` 12 passed, `tests/omnigent-fresh-install.sh` 16 passed, `tests/installer-rerun.sh` 16 passed. Without the list change the patches decline that plugin version (`tests/model-options-hook.sh`: 23 passed, 34 failed), as they are meant to |

## 0.2.18 review fixes: the Node and Antigravity stages, the launch of agy, the release gate — 2026-12-15 (Linux x86_64, bash 5.2.21)

AI reviews of the commits `c1066add0019204b0168f6b898f2e8f8d0595bbc`, `2d6155b1c7a74c09f7374b37bdb9ee62f41aef77`, `07ed86ce1a7f6523ac0565c5ebe189821ee9fac2` and `057941de2f4dc3a6e9329215c0e84fc57bf06bfb` confirmed 23, 21, 13 and 5 findings (all of them, and any later review: [OWNED-DRAFT-AUTHORITY-REVIEW.md](OWNED-DRAFT-AUTHORITY-REVIEW.md)). These suites hold the behaviour that was changed for them. All are offline and use temporary directories; `curl`, Google's archive, `systemctl` and `agy` are stand-ins.

| suite | what it pins now | result |
|---|---|---|
| `tests/node-sha256.sh` | a Node left by 0.2.17 or earlier is replaced once when the folder holds only Node's own files; with extra commands, packages or links in it, the pinned version stays in use with a warning that lists them all, and any other version makes the stage stop before it changes anything | 52 checks passed |
| `tests/antigravity-installer.sh` | a failed or broken download leaves nothing behind, costs a fresh default install only agy, and is tried again at the next run; asked for by name it is an error; Ctrl-C ends the installer; an intact release is not downloaded again, a changed one or another pin is; foreign files in the way are refused before the download; which stages each setting selects, in order; the removal commands of [ANTIGRAVITY.md](ANTIGRAVITY.md); each of its `mv` failing; what a killed run left is swept up, also where `tmp` is a link, but not what a running one uses or a file of the user's with a similar name; two runs at once | passed |
| `tests/agy-session-helper.test.mjs` (new) | the real wrapper and helper against a stand-in shared runtime: agy starts whatever the helper meets and nothing else writes to its stdout; only launches that start a conversation share anything; agy waits 3 seconds at most, for other launches and the sharing together, and only where nothing is shared yet; a detached second process does the rest and ends by itself; an Omnigent conversation waits for its own copy, for a bounded time; a settings file that is not plain JSON or has no usable `mcpServers` is left alone and named in one line; a `--gemini_dir` that Omnigent did not make for a conversation is not touched, 33 ways to be wrong; turning sharing off still cleans up; the pinned file is read again when the file system shows any change, and only then | 13 passed, about 90 s |
| `tests/cli-wrappers.sh` | added: `claude`, `codex` and `pi` start although the sync before them failed, also with stderr closed or without a reader | 37 passed; 6 of them fail with the wrappers of 0.2.17 |
| `tests/antigravity-session.test.mjs` | with the real shared-runtime archive, Pi SDK and Omnigent code, a stand-in agy and a private HOME: Omnigent starts the managed agy; the shared MCP server of a conversation answers and lists its tools; Omnigent's own entry, the login and what belongs to the user stay as they are | 2 passed, **by hand**: no CI job runs it, because it needs an installed Omnigent |
| `tests/installer-rerun.sh` | the service stage over a Pi Web that is already running: the log names the restart that is still to be done, and the installer does not do it itself | 16 passed |
| `tests/test_owned_native_acceptance.py` | the installed plugin holds its 40 files and one link, the one to the packages of Pi Web; the fixture gets that link from the lines of `install.sh` that make it. A link that is missing, leads elsewhere, is a folder or a file, or sits deeper is refused | 46 passed (2 of them belong to the next section); 3 fail with the check as it was before |
| `tests/test_owned_ci_authority.py` | `release COMMIT` with real Git and the real controller: refuses a draft, a changed bound file (also one of the same length, or with only another mode), another commit, a checkout that is not clean, and a commit in which anything but the record of the review changed since the last reviewed one, also when the name of an added file differs from a file of the record only by a space or a line break; `release.yml` asks it before anything else and cannot publish without it, starts every packaged tree once more, and publishes only the files this build made from this commit; the recorded label and the review record agree; lock, handoff and archive agree with each other | 68 passed |

Deliberately broken copies, each of which has to fail at least one of these suites: 50 of the installer (Node, Antigravity and service stages), 105 of the launch (wrapper and helper) and 86 of the gate (controller, lock, workflows; 44 of them were made by a reviewer). All are caught, and unchanged copies run through the same scripts pass. That was not so at first: of the copies the third review made, 14 of the gate and 7 of the launch got through, and before that some of ours; a case was added for each.

On 2026-12-17, on the same laptop while it was busy (load average about 12 on 16 CPUs, 3 GB of memory available), one run of `tests/test_owned_native_acceptance.py` stopped with `TEARDOWN_UNCERTAIN` in the test of the time bound (`sleep`): the last record of the test's process supervisor was not the proof that the process tree had gone. The four runs right after it passed, three of the process tests alone and one of the whole suite. That is the safe direction: the driver reports a teardown it cannot prove as uncertain, never as done. The real acceptance uses the same code and can stop the same way on a busy machine.

For this change the owned Ubuntu acceptance had not run since 2026-12-05, because a draft is refused before it starts. The check of the installed plugin that was added that evening refused every real installation, for that one link. A rehearsal on another Ubuntu 24.04 host on 2026-12-16 showed it: the real controller, driver and installer, with the Pi Web tree that a trial run of the release workflow had built (run 49554466859) in place of the job's own build step. With the check corrected, and with the step for the plugin's Omnigent that came later, the same rehearsal completed all 14 steps and left no process behind; bounds that this busy host exceeds had been raised in the copy that was rehearsed ([OWNED-NATIVE-ACCEPTANCE.md](OWNED-NATIVE-ACCEPTANCE.md)). Then the whole job ran on a GitHub runner, its own build step included, from a throwaway branch in which only the refusal of a draft had been taken out: all 14 steps completed within the unchanged bounds (run 49632771780).

`deployment-ci` runs all of them on Ubuntu except the one by hand. The macOS installer job runs `node-sha256.sh`, `antigravity-installer.sh`, `cli-wrappers.sh` and the launch suite, the shell suites under `/bin/bash` 3.2, before the full installation. The one by hand, with `PA` as the directory of an install that has Omnigent (it only reads there):

```sh
PI_TEST_OMNIGENT_PYTHON=$PA/data/omnigent-plugin/uv/tools/omnigent/bin/python \
PI_TEST_SHARED_ARCHIVE=$PWD/candidate-packages/woowtech-pi-agent-shared-runtime-0.1.7-antigravity.0.tgz \
PI_TEST_SDK_ROOT=$PA/piweb/lib/node_modules/@agegr/pi-web PI_TEST_NODE_MODULES=$PA/shared-runtime/node_modules \
  node --test tests/antigravity-session.test.mjs
```

Start-up times of the wrapper and the sharing, and how they were measured: [ANTIGRAVITY.md](ANTIGRAVITY.md#start-up-time). The same measurement before this change, on the same laptop: every `agy acp` 3.1 to 3.2 s, `agy models` 2.8 to 4.0 s; with a quarter of a core every `agy acp` 18 to 19 s. Of eight Omnigent conversations started at once four had the shared tools; now all eight have them. Omnigent's macOS login check, replayed for two minutes with its own code, took 41 % of a core; now 3 %.

## Omnigent 0.23.0 patches: the Antigravity model switch, the one step that applies them, the onboarding patch on 0.23.0 — 2026-12-17 (Linux x86_64, Python 3.12, bash 5.2.21 and a Linux-built GNU bash 3.2.0)

[OMNIGENT-PATCHES.md](OMNIGENT-PATCHES.md) describes the patches and the step. The suites are offline and use temporary directories only; HOME and PI_AGENT_HOME are temporary directories too, so nothing of the machine's own Omnigent is looked at. No agy, tmux, Omnigent host or Pi Web is started; the only processes started are short-lived fake hosts (a sleeping Python whose interpreter path is inside a temporary tool directory), killed by pid. Written and checked by AI; nobody has read or reviewed the suites or the code.

| suite | what it pins now | result |
|---|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` (new, in CI) | **A** the five fixture files (`tests/fixtures/omnigent-0.23.0`) are the wheel's own bytes (`SHA256SUMS`, and the RECORD digests of the wheel in `PROVENANCE.txt`), licence and notice are there, the patch's tables agree with them and with the pinned SHA-256 of the files that were run on the test bed · **B** it applies: six files, the pinned bytes, `.orig` of the five that existed, modes kept, a file that is a hard link into a package cache not written through, `--check` writes nothing, a second run changes nothing · **C** with the onboarding patch on `bridge.py`: either order gives the same bytes (pinned), `.orig` is the release's file, each says "already patched" afterwards · **D** every guard refuses, writes nothing and exits 0 (1 with `--strict`): each of the four gated files changed, a foreign `models.py`, another `inject_model_command`, the anchor gone or twice, a helper the function needs gone, a `bridge.py` that is not Python / not UTF-8 / missing / a symlink, other releases, no or two dist-info · **E** a read-only directory stops it part way, what was written parses and the next run completes it; a symlink or dangling symlink where `.orig` goes is not followed; four concurrent runs, 8 rounds, with readers that never see a partial file · **F** `--tool-dir`, the scope of `PI_AGENT_HOME`, the default roots · **G** every imported name exists, and every free name of `inject_model_command` is defined in `bridge.py` (an `ast` check independent of the patch's own) · **H** `inject_model_command` against a fake tmux with synthetic screens (27 scenarios: a normal switch, "Model already set to", a draft, a busy agy, no picker, no confirmation, an earlier confirmation, a dead terminal, invalid ids and names), with the text of 2026-12-05 rebuilt as the control that fails the scenarios of its two bugs; `models.py` against a fake `agy models` (the 1.5.25 sample, escape codes, bad rows, duplicates, errors, the 60 s cache) · **I** with `PA_TEST_OMNIGENT_PYTHON`: the patched copy of the real package imports and H runs on the real module | 73 passed, 0 failed; 76 with section I, run with the 0.23.0 test bed's Python (the test bed's package also carries two server-side edits of its own, which are not part of the patch); 73 under GNU bash 3.2.0 |
| `tests/omnigent-apply-patches.sh` (new, in CI) | **A** the table: every row's file exists and keeps the contract (options, prefix, exit codes, `--check` writes nothing, a second run changes nothing), the order and flags of the three rows, the step is standard-library only, `--help` carries the contract · **B** the step with fake patches: order, the options handed on, output passed on, a patch that exits 3, raises, hangs or is missing does not stop the next, `--patch-timeout`, `--total-timeout`, `--strict` · **C** a running host: deferral with the host's pid in the message, nothing deferred when there is nothing to write, `--running-host ignore`, `--check`, `--site-packages`, another omnigent's host and a mere argument do not count, neither does a running copy of the step or of a patch, the step run by the tool's own interpreter is not mistaken for the host, the `ps` branch used on macOS and the "cannot tell" answer run in-process · **D** the real patches through the step on a 0.23.0 tree, with and without a running host · **E** `install.sh` installs the step and every row before the start script, the start script and the plugin hook name no patch, the start-script block run on its own | 75 passed, 0 failed; 75 under GNU bash 3.2.0. Six deliberately broken copies of the step (own names not excluded, deferral removed, deferral without looking at `--check`, `--running-host ignore` ignored, `--check` handed to a patch that lacks it, a failing patch stopping the rest) are each caught by at least one case |
| `tests/omnigent-agy-onboarding-patch.sh` | also the excerpt of 0.23.0 and the complete 0.23.0 `bridge.py` (one line removed, 31 added, `.orig` is the release's file, the result parses); the wiring section runs the start-script block with the real step | 85 passed, 0 failed (68 before); the same under bash 3.2.0 |
| `tests/model-options-hook.sh` | the hook runs one step, `omnigent-apply-patches.py --tool-dir <tool> --running-host ignore`, with a timeout between 90 and 180 s; a step that exits 1, throws or is not there does not stop the installation | 40 passed, 0 failed (43 before: the cases that named the two patches one by one became one); the same under bash 3.2.0 |
| `tests/native-maintenance-consumers.test.py` | the same step as the stand-in in the composition with the plugin's guard | 7 passed |
| unchanged, run again over this tree | `pi-web-start-rotation.sh` 99, `cli-wrappers.sh` 37, `omnigent-fresh-install.sh` 16, `installer-rerun.sh` 16, `intel-mac.sh` 25 (the Intel-Mac check skipped), `host-name.sh` 138, `resume-no-proc.sh` 12, `agy-wrapper-argv0.sh` 10, `pi-wrapper-session-home.sh` 12, `agy-session-helper.test.mjs` 13, `test_release_packages.py` 7, `node-sha256.sh` and `macos-ci-isolation.sh` passed | all passed |

Not run: a real agy, a real Omnigent host started from a tree patched by this kit (so whether the zygote refuses forks after the onboarding patch, and whether the host picks up the model-switch patch after its restart, was not measured here), macOS, the genuine Ubuntu acceptance, and any Omnigent release other than 0.23.0 for the model-switch patch.

## Omnigent 0.23.0: the Pi model-picker patch for both releases — 2026-12-17 (Linux x86_64, Python 3.12.12, bash 5.2.21, Node 22.23.4; the real omnigent 0.23.0 wheel from PyPI, read only; the real Pi 1.4.0 that pi-web 0.10.0 ships)

`rootfs/bin/omnigent-model-options-patch.py` knew only omnigent 0.16.0, and its replacement of `pi_own_login_model_options` would fail on 0.23.0 (`_global_pi_agent_dir` is `global_pi_agent_dir` there). It now has a table with one row per release: the SHA-256 of the file it applies to and of the file it must produce. 0.16.0 gives the file the fleet has run since 0.2.x, byte for byte (`4905f708...`). 0.23.0 gets one changed line in the picker and four helpers in front of it (`b202f315...`); upstream already lists the logged-in providers and every `models.json` provider that has an `apiKey`, so the patch only asks `pi --list-models` for the providers declared **without** one. What the real Pi did when asked is in [OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 21: Pi 1.4.0 lists nothing of a provider it cannot authenticate and cannot start it either, so for the usual keyless local gateway the patch adds nothing.

| suite | what it pins | result |
|---|---|---|
| `tests/test_omnigent_model_options_patch.py` (new, in CI; `python3 -B`, no omnigent, Pi or Node needed) | **A** the committed fixtures are the wheels' own files (SHA-256 and RECORD hash) and the script's table equals the pinned values · **B** each release's pristine file is patched to the recorded hash, mode and mtime kept, `.orig` made once, bytecode dropped, a second run changes nothing, `--check` writes nothing, `--tool-dir` through a scoped `PI_AGENT_HOME`, 0.16.0 converges the output of an earlier edition · **C** the guards: any other release, none or two dist-infos, `--expected-version` narrowing and never widening, a file that is not the release it claims to be (both hashes in the message), a stale or unsafe `.orig`, a symlinked module, a failing `os.replace`, four runs at once · **D** the patched 0.23.0 picker: the diff is one line plus the helpers, nothing is started when no provider is skipped, one call with the argv, timeout, stdin and environment pinned, only declared models that Pi reports are added, every failure of the CLI leaves upstream's list and logs no output, odd JSON shapes never raise, `enabledModels` curation sees the added rows, and the launch-side `pi_own_login_serves_reference` is documented as unaware of them · **E** the wiring (`install.sh`, `pi-web-start.sh`, the plugin hook) still names the script and passes only flags it takes | 44 ran, 0 failed; 4 skipped (the two layers below) |
| the same file, layer F: `OMNIGENT_023_SITE_PACKAGES` and `OMNIGENT_023_PYTHON` point at an omnigent 0.23.0 install (by hand) | a copy of the real `credentials.py` is patched; the patched and the upstream module are loaded side by side in the install's own interpreter (`-B -I`, throwaway HOME) on config files with a stub `pi` on `PATH`: a keyed LiteLLM block starts no process and gives upstream's two rows, a keyless Ollama block starts one, a failing or missing `pi` leaves upstream's list; the ask's limit (9 s) plus the 3 s of upstream's `enabledModels` curation and 2 s of margin fits the 15 s of the host route, both numbers read from the real package | 4 ran: 3 passed, 1 skipped (layer G) |
| layer G: also `W0219_PI_NODE` and `W0219_PI_CLI_JS` (by hand) | the same, with the real Pi 1.4.0 CLI offline (`PI_OFFLINE=1`, telemetry off, empty environment, throwaway HOME and agent dir): a keyless provider alone adds nothing; an `openai` override with a key in the environment adds exactly `openai/my-local-model`; the same without the key adds nothing | 4 ran, 4 passed |
| `tests/model-options-hook.sh` (section F new, in CI) | the real script, started by the real `pi-web-start.sh` on a private copy of the committed 0.16.0 and 0.23.0 fixtures: the recorded result, `.orig` equal to the pristine file, parses, the next start changes nothing; omnigent 9.9.9 is skipped loudly and the start goes on | 50 passed, 0 failed (43 before) |
| `tests/omnigent-agy-onboarding-patch.sh`, `tests/native-maintenance-consumers.test.py` (unchanged; the neighbours in the same CI step) | as before | 68 passed, 0 failed · 7 ran, all OK |

The fixtures are `tests/fixtures/omnigent-0.16.0-pi_native-credentials.py` and `omnigent-0.23.0-pi_native-credentials.py` (the wheels' own file, no edits; `omnigent-fixtures.NOTICE.txt` has the source and the licence), and three tables from a real `pi --list-models` (`pi-1.4.0-list-models-*.txt`).

Mutation check: 32 broken copies of the script, one change each, the suite run on each. 17 are in the helper text, with the recorded hash re-recorded so that only the behaviour tests can object (every row Pi lists instead of the declared ones, a row of another width, a table accepted after a non-zero exit, 30 s instead of 9, stdin left attached, Pi started when nothing is skipped, no catch-all, no agent dir passed, `auth.json` ignored, an empty `apiKey` counted as a key, no de-duplication, managed ids not excluded, Pi's output logged, the first line taken as the header, declared names dropped, upstream's list replaced instead of extended, the picker line left as upstream's): all 17 caught by layer D. 15 are in the machinery (no check of the result's hash, version gate off, `--expected-version` widening, a backup written through a symlink, a stale backup kept, a symlinked module followed, stale bytecode kept, two dist-infos tolerated, scope guard off, mode not kept, no 0.16.0 convergence, a non-atomic write, `--check` writing, a backup made from a file that is not the pristine one, the 0.16.0 result not checked): all 15 caught by the whole suite. The concurrency case was repeated 12 times, 0 failures.

Pi made no network connection while listing: `strace -f -e trace=connect,sendto` over the Pi 1.4.0 process tree for the `openai`-override case (`PI_OFFLINE=1`, 43 `openai/*` rows, rc 0) records no `connect()`; the same trace over a Python that connects to 127.0.0.1:9 records one. Nothing here ran in a network namespace (`unshare -rn` is refused on this host).

Not run: any macOS tree (section F of `model-options-hook.sh` has a `stat -f` fallback that nothing has exercised); a real omnigent host, runner or picker route (the picker function is called in a throwaway interpreter; the HTTP route and the web page are not); the kit's own `pi` wrapper (`pi-agent-env.sh`, shared session): only the raw Pi CLI; omnigent 0.24.0 to 0.26.0 (not downloaded, not in the table, so the script skips them).

The acceptance lock row for `rootfs/bin/omnigent-model-options-patch.py` in `tests/owned-native-acceptance.lock.json` (15,697 bytes, `a2b9a4e0...`) no longer matches the file, and the lock file itself is pinned by `SOURCE_LOCK_SHA` in `tests/owned_native_acceptance.py`. Measured on a mode-644 `git archive` of the commit (a checkout made under umask 002 has mode-664 files, which the lock rejects by itself), `python3 -B tests/test_owned_native_acceptance.py` on the previous commit: 2 failures and 13 errors, all in the process-custody and sandbox cases (`os.pidfd_open` is missing from this host's Python 3.12.12 build, two interruption cases, a version-probe deadline); on this commit: 3 failures and 18 errors, the 6 additional ones all `SOURCE_INPUT_DRIFT`; with the row (bytes, SHA-256, git blob) and the `SOURCE_LOCK_SHA` pin updated in a scratch copy only: the same 2 and 13 as before, `SOURCE_*_DRIFT` 0. The lock and its pin are recomputed with the other 0.23.0 changes (plan B.7); that was left to the release step and is not in this commit.

## The assembled 0.2.19: five lines joined, the one step with five patches, the first start after an upgrade from 0.2.18 — 2026-12-17 and 18 (Linux x86_64, bash 5.2.21, Python 3.12, Node 22.x; a reference Omnigent 0.23.0 install used read only for its interpreter; load average 7 to 12 and about 8.3 GB free on the disk, so every suite ran alone)

Five branches that were written separately (`0219-infra`, `0219-agy-model-switch`, `0219-agy-rpc-instructions`, `0219-pi-model-options`, `0219-plugin-patches`) were merged, with merge commits, onto v0.2.18 (`1c49d2a`). The conflicts were in `install.sh` (the list of files `wire` installs), `tests/model-options-hook.sh`, `tests/fixtures/omnigent-0.23.0/SHA256SUMS` (the nested copy was kept and the flat one renamed `SHA256SUMS.flat`), `.github/workflows/deployment-ci.yml`, this file, `tests/intel-mac.sh`, `tests/native-maintenance-install-driver.mjs`, the Pi Web adapter fixture and `tests/native-maintenance-consumers.test.py`; each was resolved by reading both sides. The plugin built for Omnigent 0.23.0 (`0.3.45-antigravity.0`, 326,092 bytes, SHA-256 `916b3f2c...`) was added to `candidate-packages/` and to `lib/pins.sh`; the 0.3.34, 0.3.43 and 0.3.44 archives stay, because `tests/plugin-patch-coverage.mjs` fails when a vendored plugin is not in the lists of the four plugin patches.

What running the pieces together found, and what was done:

| found | how | change |
|---|---|---|
| The model-switch patch refused `runner/app.py` once the instructions patch had written it: it knew the release's file (`17ee2990...`) and its own result (`93ff11da...`) only, and the instructions patch's result (`c0cce42f...`) is a third state; both patches together give `eef84a68...`. With the five patches in the step's order the model-switch patch printed a refusal and wrote nothing. | `tests/omnigent-patch-composition.sh` (new): the five patches on the complete 0.23.0 tree | the model-switch patch accepts either state (`ALSO_GATED`) and one more fixture diff pins the combined `app.py`; the composition test fails 16 of its 35 checks against the patch as it was |
| `tests/model-options-hook.sh` section F copied only the Pi picker patch beside the start script, which now runs the step | the suite, after the wiring | it copies the step and every patch (66 passed) |
| two `E_Wiring` tests of `tests/test_omnigent_model_options_patch.py` pinned the 0.2.18 call (the start script and the hook running that patch directly) | the CI file run once over the whole tree | they pin the step's call now |
| the resume service (`woow-native-connection.service`) calls `pi-omnigent boot` and cut it off after 180 s; on the first start after an upgrade that call can be the one that holds the plugin's lock and is replacing Omnigent (minutes; killing it mid-install leaves `uv` running) | read from the plugin's source; **not seen on a host** | `pi-agent-resume.py` waits up to 780 s when the installed Omnigent is not the pinned one and 180 s otherwise; `BootTimeoutTests` (8 tests, 24 in the file; four broken copies of the script each fail them) |

The first start after the upgrade, run by hand and now in the suite. Pi Agent 0.2.19's start script runs the step over the Omnigent that is still installed, 0.16.0, before the plugin replaces it. Seven real 0.16.0 files of this machine's own install were copied read only into a scratch tree and the step was run over them (`--check`, then for real, then again): the Pi picker patch and the first-run patch say "already patched", the model-switch, rpc-port and instructions patches say SKIPPING, nothing is written, exit 0. `tests/omnigent-apply-patches.sh` has the same as five checks on the committed 0.16.0 fixtures (the two files whose patches know 0.16.0: applied with a pristine `.orig` each, nothing else created, a second run changes nothing, a running 0.16.0 host changes none of it and nothing is reported as deferred); marking the onboarding row `host_loaded` in a scratch copy of the step makes the running-host check fail.

| suite (one at a time, `umask 022`, offline, `PYTHONDONTWRITEBYTECODE=1`) | result |
|---|---|
| `python3 -m unittest discover -s tests -p test_local_resume.py` · `test_unshare_omnigent.py` | 24 OK (16 before) · 19 OK |
| `artifact-manifest.test.mjs` · `pi-web-rotate-preview.test.mjs` · `pi-web-start-rotation.sh` | 26 · 56 · 99, no failure |
| `native-maintenance-consumers.test.py` | 9 OK |
| `antigravity-installer.sh` · `node-sha256.sh` · `model-options-hook.sh` · `intel-mac.sh` | passed · 52 PASS lines, none failed · 66 passed · intel-mac: 27 passed and 2 SKIP lines without the real layers, 33 passed and 1 SKIP line (needs an Intel Mac) with them |
| `resume-no-proc.sh` · `host-name.sh` · `installer-rerun.sh` · `omnigent-fresh-install.sh` · `omnigent-pin-consistency.sh` | 13 · host-name 188 and 1 SKIP without the real layers, 194 with them · installer-rerun 15 and 1 SKIP, 16 · 16 · 7, none failed |
| `pi-agent-doctor.test.mjs` · `disk-preflight.sh` · `macos-ci-isolation.sh` · `cli-wrappers.sh` | 32 (25 before) · 68 (66 before) · "PASS (portable fixture only)" · 37 |
| `omnigent-agy-onboarding-patch.sh` · `test_omnigent_model_options_patch.py` | without the real layers: 82 and 1 SKIP · 49 OK, 4 skipped (layers F and G); with them: 85 · 49 OK, none skipped (the next table) |
| `omnigent-agy-model-switch-patch.sh` · `omnigent-agy-rpc-port-patch.sh` · `omnigent-agy-instructions-patch.sh` | without: 73 and 1 SKIP · 119 and 2 SKIP · 242 and 2 SKIP; with: 76 · 129 · 254 (the next table) |
| `omnigent-apply-patches.sh` · `omnigent-patch-composition.sh` | 92 (87 before the 0.16.0 section) · 35 |
| `agy-wrapper-argv0.sh` · `agy-session-helper.test.mjs` · `pi-wrapper-session-home.sh` | 10 · 13 · 12 |
| `tests/plugin-patch-coverage.mjs` over every vendored plugin (`--root .`) | 60 checks, none failed (the `.sh` of that name is a library the other suites source) |
| `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages <dir>` (the offline part of `release.yml`) | 7 OK · stages the three pinned archives |

**Counts by environment.** Eight suites have a layer that needs real software: the real Omnigent 0.23.0 package, psutil and httpx in a Python, the pinned uv, and for layer G the real Pi CLI. One number per suite said nothing about which of those was there (the figures `73`, `242`, `82` and `49 OK (4 skipped)` that stood in the rows above are the numbers without them, `85`, `194` and `16` the numbers with them), and CI had none of them, so those layers printed SKIP and the suite still exited 0. Both environments were measured on one machine (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4, one suite at a time, `umask 022`, `HOME` and `TMPDIR` in a scratch directory, `PI_AGENT_*` unset):

* **without**: a Python 3.12.12 with only `httpx==0.28.1` and `PyYAML==6.0.3` (what the workflow's "Python adapter fixture dependencies" step installs), no psutil, no Omnigent, no uv in reach, `PA_TEST_REQUIRE_REAL=0` (skip on purpose);
* **with**: `eval "$(tests/ci-real-environment.sh DIR)"` (uv 0.12.10 by the installer's own `ensure_uv` with its pinned SHA-256, CPython 3.12.12, and `omnigent==0.23.0` with psutil, httpx and PyYAML from `uv pip sync --require-hashes vendor/omnigent-requirements.lock`; 628 MiB, 17 s with the network) and the real Pi 1.4.0 CLI of the Pi Web tree that CI builds (`tests/ci-real-environment.sh --pi-sdk TREE`), with `PA_TEST_REQUIRE_REAL=1`.

| suite | without the real layers (skipped on purpose) | with them (what CI now builds and requires) |
|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 73 passed, 1 SKIP line | 76 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 85 passed |
| `test_omnigent_model_options_patch.py` | 49 tests OK, 4 skipped (layers F and G) | 49 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP (suite K) | 194 passed |
| `installer-rerun.sh` | 15 passed, 1 SKIP line | 16 passed |
| `intel-mac.sh` | 27 passed, 2 SKIP lines | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

With `CI=true` (or `PA_TEST_REQUIRE_REAL=1`) and the real environment missing, each of these suites now exits 1 and its FAIL line names the missing prerequisite and how to build it: model-switch 73 passed, 1 failed; rpc-port 119 and 2; instructions 242 and 2; onboarding 82 and 1; `test_omnigent_model_options_patch.py` 4 failures; host-name 188 and 1; installer-rerun 15 and 1; intel-mac 27 and 1 (and the Intel-Mac SKIP of section E, which no setup can change). The review that asked for this had measured 128 and 253 with its reference install for rpc-port and instructions; this environment gave 129 and 254, and the difference was not looked into. Not covered by the setting: skips that depend on the platform or on what the test machine is (a root or read-only install, no uv build for the machine, a fake host that did not start), the Antigravity session suite, the Paseo fetch in `model-options-hook.sh`. What only the workflow can show: that the step builds the same environment on a GitHub runner (no run of it exists yet), and how long it takes there.

**Interrupted runs of the owned suites.** A run of one of the six owned suites that is cut short (a timeout, a kill, Ctrl-C) used to leave its fixtures running: loopback servers, sleepers and double-forking children, each in the session of a guardian that was already dead. `tests/owned_suite_reaper.py` is installed by all six from `setUpModule`; `tests/test_owned_suite_reaper.py` (new, in CI, 23 tests, about 50 seconds) starts throwaway suites of the same shape with 9 processes each (a guardian's session, a plain child, a double-forker's grandchild, the orphan of a session leader that was killed, a child that starts a session of its own, a child whose own child does, a child that stays in the suite's own session after its parent ended, and a double-forker's grandchild that was left while the janitor was stopped) and ends each in turn by a failing test, an exception, SIGTERM, SIGHUP, SIGINT, SIGKILL of the suite, SIGKILL of its whole group, SIGKILL while a forked child holds the janitor's pipe open, an ignored SIGHUP followed by SIGKILL, and a normal end with the fixtures forgotten. After each it looks for every one of the 9, by number and start time, and for the janitor; none may be left. A control run with `OWNED_SUITE_REAPER=0` shows that the same SIGTERM leaves them, so that a pass means something. Twenty-three deliberately broken copies of the reaper (no sweep at the end, no exit hook, no signal handler, no janitor, a janitor that never sweeps or sits in the suite's own group, sessions not followed, descendants not followed, start times ignored, the suite's own session expanded, other users' processes not skipped, no kill, zombies or ancestors stopped, a signal that was ignored taken over, and others) each fail at least one of them; the runner for that is a scratch script, not part of the repository. The six suites themselves, run in a copy whose pins were frozen again: 46, 45, 39, 6, 21 and 21 tests, the same numbers as before, with nothing left behind and no report from the reaper; through `unittest discover` as `deployment-ci` runs the custody suites, 45, 66 and 21. Linux only, under `/usr/bin/python3` 3.12.3.

The plugin's own suites, run on a copy of its source, branch `wip/omnigent-0.23.0` (beda9dd). Python (`PI_OMNIGENT_REQUIRE_SDK=1`, the reference 0.23.0 interpreter): 169 OK. Node (`node --test --test-concurrency=2 tests/*.test.mjs`): 408 tests, 397 pass, 10 fail, 1 skipped, when run with the environment scrubbed (`env -i`). The first run, in the shell of a Pi Agent host, had 35 failures, and 25 of those did not happen once the host's `PI_*` variables were removed. The one traced to its cause: that shell has `PI_PASEO_PLUGIN_ROOT` set, and the installer tests then try to apply the host's own Paseo adapter patch to their fixture (`git apply --check` of a path under `~/.local/share/pi-agent`, which was only read). The 10 that are left are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace"): the plugin declines to clean up when it cannot read the working directory of every process, and this user cannot read `/proc/1/cwd`; a private PID namespace to run them in is refused here (`unshare -r` fails: AppArmor restricts unprivileged user namespaces). `bin/install-ui.mjs` and `src/ui-retention.mjs` are byte for byte the same in 0.3.44 and 0.3.45, so those 10 say nothing about 0.2.19.

Not run: macOS (`tests/macos-installer.mjs` and the macOS jobs), the Docker UI installer test, `npm audit`, the plugin's server-contract run, the part of the shared-runtime step that needs `npm ci` and the network (the disk has about 300 MB of room above the 8 GB floor; the shared runtime and Agent Connect packages are the 0.2.18 ones), bash 3.2 (there is no bash 3.2 here; the new tests were written for it and not run under it), the genuine Ubuntu acceptance, and anything on a live host: no Omnigent host, runner, Pi Web or service was started or stopped, and no patch was written to a real Omnigent install. Whether a 0.2.18 host really goes from 0.16.0 to 0.23.0 through the plugin's replacement (the timing, the 1 GiB check, the host start afterwards) was read from the plugin's source and its tests, and the replacement itself, with the real uv and without a server, was then run in a scratch directory (the next section); the host start afterwards, a running host and a real host's dependency set were not observed. The owned-acceptance suites are not listed here on purpose: this file is one of the files the owned-acceptance pin chain covers, so a result written here after they ran would change the pin they check; they were run after the chain was refreshed, and the integration report has their results. The 0.2.19 source changes have no AI review record yet, so `scripts/owned-ubuntu-acceptance-ci.py release <commit>` is expected to hold (CHANGED_AFTER_REVIEW).

## 0.2.19 upgrade-path fixes: the resume service's reasons, the plugin's 1 GiB in the disk plan, one wheel cache, the end-of-install report, the way back — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4, uv 0.12.10; load average 10 to 14 and 6 to 7 GB free on the disk, so every suite ran alone)

Written and run by an AI agent; no person has read the code or these results. Every suite ran with `env -u PI_AGENT_HOME -u PI_AGENT_DATA_DIR`, a scratch `HOME` and `TMPDIR`, and `umask 022`; none touched an installation or a running host. Mutation checks were run on scratch copies of the files.

| suite | what it pins | result | fails without the change |
|---|---|---|---|
| `python3 -m unittest discover -s tests -p test_local_resume.py` | the reason of a failed boot is read from the resumption, the initialization (`phase`, `error`, `issues`, codes in parentheses) and the top-level `error`; against a remote server busy, unfinished installation (`DEPENDENCIES_MISSING`, `OMNIGENT_UPGRADE_PENDING`, download failure) and an initialization that names no reason are retried every 60 s while the budget lasts, and `MAINTENANCE_PRESERVATION_REQUIRED`, `HOST_NAME_COLLISION`, `DATA_DIR_UNSAFE`, a login that is needed stop at once; the plugin's real answers (captured from its `boot()` and `prepare()` of commit `beda9dd`) are the cases; `BOOT_TIMEOUT_REPLACING` is above `BOOT_TIMEOUT`, at least 600, at most the budget and the budget is below `TimeoutStartSec` | 38 OK (24 before) | the 0.2.18 reading: 9 failures and 1 error; no clamp of the boot to the budget left: fails; 780 changed to 180, 1, 599 or 781: fails (the old tests pass with 180) |
| `bash tests/disk-preflight.sh` | the plugin's 1 GiB as a row before the replacement row, the replacement from measured sizes, the update need over 0.2.18 (2868 MiB, 2768 with a prebuilt Pi Web; 2059 and 2321 MiB are refused; at integration 4033 and 3933, see the section at the end), a warm and a cold plan, no floor on a first install or with Omnigent at the pinned release | 86 passed (66 before); **at integration, with the final plugin's rule, 90 passed:** the update need is 4033 MiB (3933 with a prebuilt Pi Web) and 2059, 2321, 2868 and 3776 MiB are refused (section at the end) | the old `lib/common.sh` and `install.sh`: 66 passed, 20 failed |
| `bash tests/installer-rerun.sh` (`PI_TEST_UV` set) | the omnigent stage installs from `data/omnigent-plugin/uv-cache` with `UV_LINK_MODE=copy` (`clone` on a simulated Mac), makes the plugin's folder private only when it creates it, removes `tmp/uv-cache` after a good run and keeps it when the sync fails or when it is a link, writes nothing under an inherited `PI_AGENT_DATA_DIR` | 31 passed (16 before) | the old `install.sh`: 21 passed, 10 failed |
| `bash tests/omnigent-upgrade-report.sh` (new, in CI) | the end-of-install report against answers of `pi-omnigent status` written by hand (pending with and without a recorded reason, another issue code, control characters, a long reason, nothing pending, not JSON, no `pi-omnigent`, no node), the wiring in `main()` (after `fetch`, `wire` and `service` only, last of what is said, never failing an install), and the pinned plugin's own `status` over a stand-in Omnigent 0.16.0 with and without a reason in its state | 25 passed (**38 at integration:** the answers of the final plugin, section at the end) | five variants of `install.sh` (no report; any `upgrade` object; the plugin's text printed as it is; no call from `main()`; any issue taken for the reason) fail 25, 1, 2, 4 and 1 checks |
| `omnigent-fresh-install.sh` · `omnigent-pin-consistency.sh` · `test_unshare_omnigent.py` · `resume-no-proc.sh` | unchanged suites over this tree | 16 passed · 7 passed · 19 OK · 13 passed | |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) · `model-options-hook.sh` · `cli-wrappers.sh` · `macos-ci-isolation.sh` · `test_release_packages.py` | unchanged suites over this tree | 27 passed · 66 passed · 37 passed · "PASS (portable fixture only)" · 7 OK | |
| `host-name.sh` | unchanged suite over this tree | 188 passed, 1 skipped (the same on a scratch clone of `3cc8977`) | |

Run with the real pinned uv 0.12.10 and the real PyPI, in a scratch folder (not in CI):

| run | result |
|---|---|
| `install.sh omnigent` over an empty install root, with the real lock | exit 0 in 11 s; venv 455 MiB, wheel cache 475 MiB in `data/omnigent-plugin/uv-cache`, Python 104 MiB (the plan says 1050 MiB for the three); no file of the venv with a second name; no `tmp/uv-cache`; run again: 2.5 s, nothing downloaded, nothing written |
| uv experiments against a local index with PEP 658 metadata (PyPI serves it too: the `.metadata` of the Omnigent wheel answers 200) | copy mode gives files with one name and the default hardlink mode gives two; the stage's `pip sync` followed by a plugin-style `tool install` fetched metadata and no wheel; `uv tool install --offline` straight after the stage's `pip sync` fails, and works after one online resolution; two uv processes on one cold cache each fetched every wheel once and both installs were complete; `uv cache prune` reported nothing unused and `--ci` removed the unpacked wheels (6.1 of 6.2 MiB) |
| the plugin half of the way back (`docs/OPERATIONS-GOTCHAS.md` section 28): the real plugins `0.3.45-antigravity.0` and `0.3.44-antigravity.0` (sha256 of the second checked against the pin of 0.2.18), `PI_OMNIGENT_STATE_DIR` in the scratch folder | 0.3.45 `install-dependencies`: Omnigent 0.23.0 in 18 s, guard `applied`; 0.3.44 `install-dependencies` over it: `ok: false`, `MAINTENANCE_PRESERVATION_REQUIRED`, `wrong-core-distribution-version-or-path`, nothing changed; 0.3.44 `install-dependencies --update`: 0.16.0 in 9 s, guard `applied`, cache 72 MiB larger; tool folder moved away and its two links left: fails in 3.5 s with the plugin's network message (uv: "Executable already exists: omni"); the links moved too: 0.16.0 in 4 s, guard `applied`, and a second run changed nothing |

Not run: macOS (and so the Mac side of `UV_LINK_MODE=clone` and of the way back), a live host, a server (so whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote, and whether an unarchived conversation can be continued), the installer of 0.2.18 over an installation of 0.2.19, restoring a copy of the old environment kept before an upgrade, plugin 0.3.45's replacement of an older Omnigent (its 1 GiB check, `OMNIGENT_UPGRADE_PENDING` and the restart): read in its source, not run at that time (the replacement of the final build was run later the same day, see the section at the end); only its `status` over a stand-in and its fresh `install-dependencies` were. `tests/test_owned_native_acceptance.py` is red here with `SOURCE_INPUT_DRIFT` (3 failures, 18 errors), and it is red the same way on a scratch clone of `3cc8977`, so this environment could not say whether the chain was current (it was recomputed at integration, see the section at the end); the commits of this work change files the chain binds by hash (`install.sh`, `lib/common.sh`, `rootfs/bin/pi-agent-resume.py`, `docs/TESTING.md`, `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md`, `.github/workflows/deployment-ci.yml`; `README.md` and `docs/RELEASE-PREPARATION.md` are bound by no hash, and only the rule that nothing outside the review record may differ between the last reviewed commit and the tagged one guards them), so the chain has to be recomputed after the last change to any of them.

## Review fixes for the Omnigent patches: the model switch, `--check` of the Pi picker patch, an unknown host state — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.12, Node 22.23.4; a reference Omnigent 0.23.0 install with its Python 3.12.3, used read only; load average 10 to 12 and about 7 GB free on the disk, so every suite ran alone)

Three changes, all written by AI and none read by a person. Every suite ran with `PI_AGENT_HOME` and `PI_AGENT_DATA_DIR` removed and with HOME, the temporary directory and every package cache in a scratch directory; no real Omnigent host or runner, Pi Web, service, tmux or agy was started, stopped or signalled (the only processes the suites started are the stand-ins they start and kill themselves: sleeping Python processes that stand in for a host, and the real start script run on private copies with a `pi-web.js` that exits at once), and nothing was written to the reference install (checked: no file in it is newer than the start of the run).

| change | what it is | where it is checked |
|---|---|---|
| `inject_model_command` and the runner's handler of `omnigent-agy-model-switch-patch.py` rewritten | the input box before the command (nothing, or one of agy's own mode hints, also when a narrow pane wraps it over rows), the highlighted row, separate waits for the list and for the answer, the model named in agy's answer, taking out what was typed on every failure, and a reason, status and code for every refusal instead of the generic 503 | `tests/omnigent-agy-model-switch-patch.sh`, sections G, H and I |
| the step runs the Pi picker patch with `--check` (`has_check` True) | the script reports "needs the patch" or "would be converged to the current edition" and writes nothing | `tests/omnigent-apply-patches.sh`, `tests/omnigent-patch-composition.sh`, `tests/test_omnigent_model_options_patch.py` |
| the step defers a host-loaded patch when it cannot tell whether a host of this install runs | no `/proc`, a `/proc` that does not list the step, no working `ps`, a `ps` that fails, hangs or does not list the step: one plain line, the patch is not written, `--strict` counts it; a normal Mac (no `/proc`, a working `ps`) is not affected | `tests/omnigent-apply-patches.sh` (the `ps` branch and the no-`/proc` branch, in-process, 14 groups) |

| suite | before (3cc8977) | after |
|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 73 passed · 76 with the reference layer (`PA_TEST_OMNIGENT_PYTHON`) | 74 passed · 78 with the reference layer, 0 failed |
| `omnigent-apply-patches.sh` | 92 | 107, 0 failed |
| `omnigent-patch-composition.sh` | 35 | 35, 0 failed (the pinned bytes of `bridge.py` and `native_controls.py` changed; the check that pins them passes on the new ones) |
| `omnigent-agy-rpc-port-patch.sh` | not run before the change | 128 passed with no installed omnigent (the layers that need one skipped) · 129 with the reference install, 0 failed |
| `omnigent-agy-instructions-patch.sh` | not run before the change | 242 · 254 with the reference install, 0 failed |
| `omnigent-agy-onboarding-patch.sh` | not run before the change | 82 · 85 with the reference install, 0 failed |
| `test_omnigent_model_options_patch.py` | 49 tests, 1 failing once `has_check` was True (an `E_Wiring` test pinned `False, False`) | 50 tests OK; the `E_Wiring` test pins `False, True`; a new test pins `--check` on a file an earlier edition left; 4 skipped without the reference layer |
| `model-options-hook.sh` | not run before the change | 66 passed, 0 failed (a copy of the Node 22.23.4 binary as `PA_TEST_NODE`; the pinned plugin archives are in `candidate-packages`, so nothing was downloaded) |

What the model-switch suite does with the function: the function is cut out of the patched `bridge.py` and driven against a fake agy terminal on a fake clock (the screen is built from the layout of the captures from the 0.23.0 test bed and the strings of agy 1.5.25, with made-up model names): 114 scenarios, among them the four hints at widths from 80 down to 30 columns, wrapped at a space and in the middle of a word, text that only looks like a hint, the highlighted row, the only row, another row highlighted, a list drawn above the box, an id that starts or ends another id, an answer that names the requested model, another one, a longer or a shorter name, a wrapped name, a stale answer, an answer that scrolled off, the two waits (a list that takes 4.4 s and an answer 4.6 s after Enter), the clearing on each failure, a list that stays open, a terminal that ignores the keys. The text of 2026-12-17, kept as `tests/fixtures/agy-inject-model-command.2026-12-17.py`, runs over the same scenarios as a control and fails 53 of the 114. The handler (21 answers: a switch that worked, each refusal, every other error, an attribute that is not what the function sets) runs the same way, and in section I on the real 0.23.0 package: the real `bridge.py` module with the 114 scenarios and the real namespace of `native_controls.py` with its own response classes. When the tests were written, 20 deliberate changes to the function (no clearing, no check of the highlighted row, one shared deadline, any answer counting as success, ...) and 9 to the handler were each caught by at least one scenario; those changed copies are not kept and are not part of CI.

Not run: **a real agy, a real tmux, a test bed, a server, a Mac or a host**: the rewritten function and handler were never run against any of them, and the list that agy draws for `/model <id>`, the keys `C-a`, `C-k` and `Escape` in agy, and a hint that wraps in a narrow pane are assumptions (OMNIGENT-PATCHES.md, "What was assumed, not seen"). The apply step's `ps` branch ran against a fake `ps` and a fake `/proc` only; on a real Mac the kit's look at the process list and the plugin's own `toolInUse` use different rules (not compared). `tests/owned-native-acceptance.lock.json` and the files bound to it pin every `rootfs/bin` file, so they are out of date after this change and were not refreshed here (the commit that refreshes them is meant to be redone after the last change to a frozen file; this file is one of the files the chain covers, so this record changes its pin too). Not run either: bash 3.2, macOS, the Ubuntu acceptance, the suites of the earlier tables that this change cannot reach (`omnigent-pin-consistency.sh` and the rest), and the plugin's own suites.

## The upgrade from Omnigent 0.16.0 to 0.23.0, rehearsed with the real uv and no server — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4, uv 0.12.10)

Until now every test of the step that decides whether a v0.2.18 host survives 0.2.19 (the plugin removing and rebuilding its own Omnigent) ran with a fake uv. `tests/upgrade-rehearsal.sh` runs it with the real tools, in a directory of its own, and `tests/upgrade_rehearsal_index.py` is the package index it uses to make a download fail. The CI job `upgrade-rehearsal` of `deployment-ci.yml` runs the script on `ubuntu-24.04` (its own job, limit 40 minutes, 15 for each of its two steps, `fetch-depth: 0` because the 0.2.18 commit has to be in the clone). Both files are AI-written and have had no review by a person. Neither is one of the files that the owned-acceptance pin chain covers (this file and the workflow are).

**What it builds.** The old world is what a v0.2.18 host has: that release's `rootfs/bin` files, its plugin 0.3.44-antigravity.0 (taken from git at the commit of `v0.2.18`, its SHA-256 checked against that commit's `lib/pins.sh`) patched by that release's two plugin patches in the installer's order, the pinned uv 0.12.10 (built by `install.sh`'s own `ensure_uv`, SHA-256 from `lib/pins.sh`), and the Omnigent 0.16.0 that this plugin installs itself with `pi-omnigent install-dependencies`, its packages held to the 94 pins of that release's `vendor/omnigent-requirements.lock` (`UV_CONSTRAINT`). It does not run `install.sh`: it copies what `stage_fetch` puts in place. The new world is this checkout's `rootfs/bin` files and lock and the plugin that `lib/pins.sh` pins (SHA-256 checked), patched the same way, with the lock where `pi-agent-env.sh` hands it to the plugin as `PI_OMNIGENT_UV_CONSTRAINTS`. The upgrade is `pi-omnigent install-dependencies --update`, the replacement that a start of Pi Web does by itself when it finds the drift. Every command of a world runs under `env -i` with `HOME`, `TMPDIR` and `PI_AGENT_HOME` inside the directory given on the command line, which must be new or empty and is the only place written to. The engine wrappers (`claude`, `codex`, `pi`, `agy`) are left out of the worlds, because the plugin would then require tmux for them and they have nothing to do with the replacement. The interpreter of the tool environment is the machine's `/usr/bin/python3` (3.12.3), which uv uses before it downloads one; a real host's may be a uv-managed 3.12.12.

**Scenario A, the clean replacement (expected to pass).** 26 checks: exit status 0, `ok` true, no issues, `changed`, `installed` is `["omnigent"]`, `upgrade` is `applied` from 0.16.0 to 0.23.0, the plugin's maintenance guard ok with core version 0.23.0 and state `applied`; the tool environment and the launcher say 0.23.0 and every pin of the new lock is installed (94 packages; for the two that the lock pins twice, the pin whose marker fits this machine) and `omnigent`, `psutil`, `httpx` and `yaml` import; the guard run again on its own says `verified`; the kit's patches are all in place (`omnigent-apply-patches.py --check`); no `omnigent*-0.16.0.dist-info` is left outside uv's cache; the launcher still points into the tool environment; nothing new beside the environment under `uv/tools` or in `bin` (so no aside copy is left); a second `install-dependencies` changes nothing.

**Scenario B, the download fails after the resolution (expected to pass against the plugin pinned now, 0.3.45-antigravity.0 -- built from `0aac105` when this was first written, from `c8213d3` since review round 2 was integrated -- and to fail against 0.3.44 and against the first candidate of 0.3.45, `beda9dd`).** The index serves every project page and every file's metadata from PyPI, so uv resolves; for the wheel of omnigent 0.23.0 it waits 20 seconds and then answers 404. Asserted: while the download is held back and after it has failed, the old environment is still there and works (the tool directory file for file, mode and SHA-256 as before, the launcher pointing where it did, Omnigent 0.16.0, the imports, nothing new in `uv/tools` or `bin`); the command fails with `ok` false and an issue; its text says why (it matches `download|404|not found|HTTP`) and that the old Omnigent was kept (it matches `kept|keeps|restored|unchanged|still|previous|intact|in place|remains|stays|rolled back`; both patterns can be set); and a retry against a healthy index ends with 0.23.0, the guard ok and nothing left over. 0.3.44 and the first candidate of 0.3.45 (`beda9dd`) replace with `uv tool install --force`, which removes the working environment before it downloads anything (measured with uv 0.12.10; review upgrade-path F1), so B fails against them, and the run says so in its summary (`UPGRADE_PLUGINS_WITHOUT_RESTORE` lists the versions known to lack the mechanism: now 0.3.44 only). The final build of 0.3.45 (`0aac105`, and `c8213d3`, which replaced it and is the one vendored now) downloads first, sets the old environment aside, installs offline and puts the old one back when anything fails; B passes against both. B's assertions are written for that mechanism and its wording.

| run (this machine, one world at a time, scratch `HOME`, with the network) | result |
|---|---|
| A against the first candidate of 0.3.45 (`beda9dd`) | 26 passed, 0 failed; the old world takes 12 s and is 966 MiB, the replacement 9 s |
| B against the first candidate of 0.3.45 (`beda9dd`) | 10 passed, 10 failed, the summary labels it as the known gap. What failed: during the download the tool environment already reports no Omnigent and the launcher is gone; the output is the plugin's generic "Omnigent dependency installation failed. Check container network access, uv, and registry access, then retry." (it neither names the download nor says the old Omnigent was kept); afterwards the tool directory holds 1 entry instead of 7,993, the launcher cannot run, nothing imports. What passed: the index did refuse the wheel, the command failed with `ok` false and an issue, and the retry converged to 0.23.0 with the guard ok and nothing left over |
| B against a throwaway prototype (scratch only, not in the repository) that warms the cache with `uv pip install --target` first, adds `--offline` to the replacement and reports "could not be downloaded; the previous Omnigent 0.16.0 was kept" | 20 passed, 0 failed (given with `UPGRADE_NEW_PLUGIN_TGZ`), which shows that the assertions can pass and that B tells the two mechanisms apart; the prototype is not a proposal for the plugin |
| the fresh scratch runs of both scenarios in one invocation (`UPGRADE_SCENARIOS` unset), against the first candidate | A passed, B failed as above, exit status 1 (a failed assertion; 2 would be a rehearsal that could not be set up), 82 seconds in all |
| **at integration, 2026-12-18:** both scenarios in one invocation against the final build, the plugin that `lib/pins.sh` pinned then (`0aac105`; the same rehearsal on `c8213d3` is in the section on the integration of review round 2 below), uv 0.12.10 by `ensure_uv`, the real PyPI | **A: 26 passed, 0 failed** (old world 13 s and 966 MiB; the replacement 10 s). **B: 20 passed, 0 failed**: the wheel of omnigent 0.23.0 refused with a 404 after the 20 s stall, the old environment intact file for file during and after (7,993 entries), the launcher unchanged, the command failed after 26 s with status 1 and the message "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (...404 Not Found...). Check the network and the package index, then run pi-omnigent repair --update. (OMNIGENT_UPGRADE_PENDING)"; the retry against the healthy index ended with 0.23.0, the guard ok and nothing beside the environment. Exit status 0, about 2 minutes 5 s in all |

**Running it by hand** (Linux; needs `git` with the 0.2.18 commit in the clone, `node` 20 or newer, `python3`, `curl`, `setsid`, network access to github.com, pypi.org and files.pythonhosted.org, about 2.5 GB of disk and 5 to 10 minutes per scenario; it will not start a scenario below 3,000 MiB free):

```
env -i PATH="$PATH" HOME="$(mktemp -d)" TMPDIR="$(mktemp -d)" bash tests/upgrade-rehearsal.sh /tmp/upgrade-rehearsal   # A and B, logs in /tmp/upgrade-rehearsal/logs
UPGRADE_SCENARIOS=A bash tests/upgrade-rehearsal.sh DIR                      # one scenario
UPGRADE_NEW_PLUGIN_TGZ=/path/to/woowtech-pi-omnigent-plugin-X.tgz bash tests/upgrade-rehearsal.sh DIR   # a plugin that lib/pins.sh does not pin yet
```

Settings, all optional: `UPGRADE_SCENARIOS` (default `A B`), `UPGRADE_OLD_COMMIT` (default the commit of v0.2.18), `UPGRADE_OLD_RESOLUTION` (`locked`, or `fresh` to let uv resolve the old Omnigent afresh as a host did: 45 of the 94 pins differed from the old lock on 2026-12-18, but then the old world moves with PyPI), `UPGRADE_STALL_SECONDS` (20), `UPGRADE_TIMEOUT_SECONDS` (900 per command), `UPGRADE_MIN_FREE_MB` (3000), `UPGRADE_REASON_PATTERN`, `UPGRADE_KEPT_PATTERN`, `UPGRADE_PLUGINS_WITHOUT_RESTORE`, `UPGRADE_NEW_PLUGIN_TGZ` and `UPGRADE_KEEP=1` (keep the worlds). Exit status 0 passed, 1 an assertion failed (the `FAIL` lines say which), 2 the rehearsal could not be set up (says nothing about the code under test). Run on a machine with a Pi Agent install, it was only run with `env -i` and a scratch `HOME`; it was not run with the caller's own `PI_AGENT_*` variables set.

**Not covered, and not run.** A SIGTERM of the command in the middle of the download or of the install, and a cold cache with the network cut off (the review asked for both; the stall and the 404 are the failure that was reproduced), `pi-omnigent repair --update` and the whole thing on a Mac, a running Omnigent host or a process that runs from the old environment (the plugin's in-use check), and the dependency set of a real host (the old world is built from the old lock, so it differs from the new one in four pins; the `fresh` mode is the other extreme and was not run). The workflow job was parsed (PyYAML) and the workflow tests were run on it; it has not run on GitHub, so its time on a runner and whether the runner's network and `/usr/bin/python3` behave as here are unknown. The script was run at integration against the plugin that restores (rows above): A 26 and B 20 checks passed. More cases that the script does not cover (a dead proxy and a cold cache, a kill of the whole command, a kill after the old copy was set aside, a host whose old dependencies were resolved afresh) were run by hand in the section at the end.

## 0.2.19 integrated: the review fixes merged, the final plugin build vendored, the end-of-install report and the disk plan corrected, the pin chain recomputed — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3 and 3.12.12, Node 22.23.4, uv 0.12.10; load average 10 to 16 and about 6 GB free on the disk for most of it, so every suite ran alone)

Written and run by an AI agent (the integrator of the workflow); no person has read the code or these results. Everything ran under `env -i`, with `HOME`, `TMPDIR` and the caches of uv and npm in a scratch directory, no `PI_AGENT_*` variable, `umask 022`, one suite at a time and `PA_TEST_OFFLINE=1` except where it says network; `PA_TEST_NODE` was a copy of the Node 22.23.4 binary and `PI_TEST_UV` a copy of uv 0.12.10. No Omnigent host, runner, Pi Web, service or live install was started, stopped or written to. Read only: the live install (the dependency list of its Omnigent, for the comparison below; its Pi 1.4.0 package and Pi Web tree, for layer G and for the plugin's own tests) and the reference Omnigent 0.23.0 install that the earlier sections used.

**Merged.** `wip/0219-fix-upgrade` (`55a71ab`), `wip/0219-fix-patches` (`9af2721`) and `wip/0219-fix-ci` (`7ed17fa`) went onto `3cc8977` with merge commits, no fast-forward and no squash. The conflicts were in this file (every section of both sides kept), in `docs/OMNIGENT-PATCHES.md` (the two rows for the model-switch tests joined) and in the header comment of `tests/omnigent-agy-model-switch-patch.sh` (joined).

**The plugin.** `0.3.45-antigravity.0` was vendored again, from the plugin's commit `0aac1050...` (the branch `wip/omnigent-0.23.0`, local and not pushed): `git archive` of that commit and `npm pack --ignore-scripts --offline` in a scratch folder give a file of 354,326 bytes with sha256 `d372920e3d22ce4ecf948df4c9be34413ddaf7fd0a0c769dc51c62775acb23ca`, byte for byte the file the plugin's fixer made. It has 42 files, two more than the first candidate (`beda9dd`, sha256 `916b3f2c...`): `src/replace.mjs` and `src/upgrade-text.mjs`. Its `package.json` still says `0.3.45-antigravity.0`, so the version string does not tell the two builds apart; only the hash does (`lib/pins.sh`, `candidate-packages/manifest.json`, the constants of the owned-acceptance controller and driver, `docs/RELEASE-PREPARATION.md`). Review round 2 replaced this build in turn by the one of `c8213d3` (358,282 bytes, sha256 `b93c654b...`; the section on its integration below).

What putting the pieces together found, and what was done about it, each in a commit of its own:

| found | how | change |
|---|---|---|
| `tests/omnigent-upgrade-report.sh` failed 1 of its 25 checks over the merged tree, and the end-of-install report did not follow the answers of the final plugin: it showed the plugin's derived issue (nothing was ever tried) as if it were a reason, printed the plugin's Chinese text, named `repair --update` where the plugin names `repair` (a replacement that was interrupted or is being put back), and called a copy damaged when the plugin only had a replacement pending | the merged suite; then the final plugin's `status()` (`upgrade` with `hints` in three languages, `reason`, `damage`, `command`; `issue` with `derived: true`), read in its source and fed to the report as hand-written answers | `report_omnigent_upgrade()` in `install.sh` says the English hint of `upgrade` or the English details of a stored issue, says "has not tried yet" for a derived issue, takes the command from `upgrade.command` and says "damaged" only for a damage token on an unchanged release; `omnigent-upgrade-report.sh` has 38 checks (25) |
| the disk plan counted only the plugin's 1 GiB, and the final plugin wants the old copy, a new copy and 1 GiB free before it replaces anything (565 + 600 + 1024 = 2189 MiB for the environment of 0.16.0, `replacementDisk` in its `src/upgrade.mjs`): a disk with 2868 to about 3776 MiB free passed `install.sh`, the installation said done and the plugin deferred the replacement (`OMNIGENT_UPGRADE_PENDING`, `low-disk`) | the plan against the plugin's formula; `bash tests/disk-preflight.sh` with 2868 and 3776 MiB free | `lib/common.sh`: the row of the plugin's room is the old copy, a new copy and 1 GiB; an update over 0.2.18 needs 4033 MiB (3933 with a prebuilt Pi Web; 1588 for the steps before the plugin, 2189 and 256 of margin), a fresh install 5769 MiB with Antigravity and 5136 without, as before; `disk-preflight.sh` has 90 checks (86, and 2059, 2321, 2868, 3776 MiB free are refused) |
| the component freeze lacked `tests/owned_suite_reaper.py`, which six of its bound suites import: a change to it would not have changed a pinned hash, and the freeze says that it holds every helper its suites use | the imports of the thirteen suites in the role `safetySuites` | the file is a custody helper row of the freeze: 36 rows, 45 installed plugin members (the two files that the final plugin adds), 91 files bound by hash; the counts in the tests and in the owned-acceptance documents follow |
| the rehearsal's scenario B was written to fail against the plugin pinned in the repository, and the workflow step said so | the rehearsal, run against the final build (below) | its header, the default list of builds that lack the restore (now 0.3.44 only) and the step name say that B passes against the final build |
| README, the operations notes, `RELEASE-PREPARATION.md` and the lock's header disagreed with each other and with the plugin: 2.8 GiB and a bare 1 GiB for the update, the plugin's replacement described as removing the working environment first, "hash-locked" for installs that check no hash, no size for the change of dependencies | reading them against the plugin's source, the lock and a live 0.16.0 install (read only) | the four documents say the same: which installs check hashes, the size of the change (below), the room, the reasons and the way the replacement works; the README lists what changed since the first candidate by finding |

**Hashes and the size of the dependency change.** The lock has 94 packages (96 pins; two are pinned twice, for Intel Macs and for the rest). `uv pip sync --require-hashes vendor/omnigent-requirements.lock` is what the omnigent stage runs, and the plugin's download before a replacement runs `uv pip install --require-hashes` over the same lock; the plugin's very first installation on a machine that has no Omnigent is `uv tool install --constraints` and checks no hash. The environment that CI builds from the lock (`bash tests/ci-real-environment.sh DIR`, with the network) was built here in 22 s and 629 MiB: `omnigent 0.23.0 psutil 7.2.2 httpx 0.28.1 PyYAML 6.0.3`. Read only against the plugin's own Omnigent 0.16.0 on a live Linux host (94 distributions, installed 2026-11-23, resolved afresh by uv then): 64 pins are the same, 26 are older in the lock (alembic 1.20.1 to 1.20.0, anyio 4.16.0 to 4.15.1, claude-agent-sdk 0.2.176 to 0.2.163, fastapi 0.162.0 to 0.142.2, pydantic 2.14.2 to 2.13.5, pydantic-core 2.50.2 to 2.46.5, sqlalchemy 2.1.6 to 2.1.1, starlette 1.10.0 to 1.7.0 and 18 more), 4 are newer (`omnigent`, `omnigent-client` and `omnigent-ui-sdk` 0.16.0 to 0.23.0, certifi 2026.10.23 to 2026.11.20), and `cryptography` 50.0.2 and `argon2-cffi-bindings` 26.1.0 are the same. A fresh resolution on the day of the runs below differed from the lock in 47 of 94 pins. That host had a stray empty `omnigent-omnigent-0.23.0.dist-info` and no core dist-info (nothing was changed there); the final plugin treats such a copy as replaceable.

The matrix of the kit's suites, as `.github/workflows/deployment-ci.yml` runs them (node suites with `--test-concurrency=2`; `python3` is `/usr/bin/python3` 3.12.3, `umask 022`). No suite wrote into the work tree: `git status` was clean after every list.

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `python3 -B tests/test_unshare_omnigent.py` | 38 OK (24 before the fixes) · 19 OK |
| `tests/artifact-manifest.test.mjs` · `tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 26 pass · 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` · `tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` (offline part) · `tests/node-sha256.sh` · `tests/model-options-hook.sh` | "tests passed" (no count printed) · 52 PASS lines, none failed · 66 passed |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 16 passed · 38 passed · 7 passed |
| `tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 90 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed (92 before the fixes) · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (80 s) · 12 passed |
| `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` (the offline part of `release.yml`) | 7 OK · stages the three archives, the plugin among them with sha256 `d372920e...` (`b93c654b...` since review round 2) |

**Counts by environment.** The eight suites with a layer that needs real software, each in three environments: *without* (a Python 3.12.3 venv with only `httpx==0.28.1` and `PyYAML==6.0.3`, `PA_TEST_REQUIRE_REAL=0`: the layers skip on purpose); *reference* (the read-only Omnigent 0.23.0 reference install's Python and site-packages as `PA_TEST_OMNIGENT_PYTHON`, `PA_TEST_REAL_PYTHON`, `PA_TEST_PYTHON`, `OMNIGENT_023_PYTHON`, `PA_TEST_OMNIGENT_SP` and `OMNIGENT_023_SITE_PACKAGES`, no install home, and the Pi 1.4.0 CLI of the live tree read only as `W0219_PI_CLI_JS` with a scratch copy of node as `W0219_PI_NODE`); *real* (what CI builds and requires: `eval "$(bash tests/ci-real-environment.sh DIR)"` and `--pi-sdk` over the same Pi tree, `PA_TEST_REQUIRE_REAL=1`).

| suite | without | reference | real |
|---|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 74 passed, 1 SKIP line | 78 passed | 78 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) | 85 passed |
| `test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, none skipped | 50 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP | 194 passed | 194 passed |
| `installer-rerun.sh` | 31 passed | 31 passed | 31 passed |
| `resume-no-proc.sh` | 13 passed | 13 passed | 13 passed |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines |
| `intel-mac.sh` with the network and the real uv | | | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

The first candidate had 73 (without) and 76 (real) for the model-switch suite, 119 and 129 for rpc-port, 242 and 254 for instructions, 82 and 85 for onboarding and 49 tests for `test_omnigent_model_options_patch.py`; the fixes added 1 and 2 checks to the model-switch suite, 15 to the apply step (92 to 107), 1 test to the model-options file (49 to 50), 15 to `installer-rerun.sh` (16 to 31), 14 to `test_local_resume.py` (24 to 38) and 4 to `disk-preflight.sh` (86 to 90, the last four from the integration). Nothing in this table has a failing check; with the real environment each suite requires its layers (`PA_TEST_REQUIRE_REAL=1`) and none was skipped, except the Intel-Mac section.

**The plugin's own suites at `0aac1050...`** (the build of that time; the run on `c8213d3` is in the section on the integration of review round 2 below), from `git archive` of that commit in a scratch folder (the plugin's repository was only read). Python (`node bin/test-python.mjs`, `PI_OMNIGENT_REQUIRE_SDK=1`, the reference interpreter): 169 tests OK, 2 skipped. Node (`node --test --test-concurrency=2 tests/*.test.mjs`, `PI_TEST_UV` the pinned uv, the Pi 1.4.0 tree of the live installation read only as `PI_OMNIGENT_SDK_ROOT` and as `node_modules` of the working directory, which is where the image has it): 489 tests, 478 pass, 10 fail, 1 skipped, 225 s. The 10 are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace": the plugin declines to clean up when it cannot read the working directory of every process, and this user cannot read `/proc/1/cwd`); `bin/install-ui.mjs` and `src/ui-retention.mjs` are byte for byte the same in 0.3.44 and in the build of `0aac105` (`c8213d3` changed `bin/install-ui.mjs`, for the lock of a killed command; the same 10 tests fail there). Two runs before that one failed more, for want of prerequisites of the scratch folder and not of the code: without the Pi SDK in reach, 32 of 486 tests failed (the tests that load the Pi SDK); with the SDK root set but not reachable from the working directory, 13 failed: the 10 above, `tests/extension.test.mjs` (which needs `typebox`, resolved from the package or from `/usr/local/lib/node_modules/@agegr/pi-web`) and the two CLI tests of `tests/doctor.test.mjs` (they start the CLI with a fixed environment, which finds the SDK only in the working directory or in that image path). With the Pi tree in the working directory's `node_modules`, those 25 tests (`extension` and `doctor`) pass. The suites of the replacement: `tests/replace.test.mjs`, `tests/replace-uv.test.mjs` (with the real uv), `tests/upgrade.test.mjs` and `tests/upgrade-text.test.mjs`.

**The replacement, run by hand with the real uv 0.12.10 and the real PyPI**, in scratch folders under `env -i` (`HOME`, `UV_CACHE_DIR` and the plugin's state directory inside them), no Omnigent server: the old world is what a 0.2.18 host has (the files of `v0.2.18`, plugin `0.3.44-antigravity.0` from `1c49d2a`, patched in the installer's order, Omnigent 0.16.0 installed by that plugin's own `pi-omnigent install-dependencies`, 966 MiB), the new world this tree's `rootfs/bin` files, the lock and the final plugin; the upgrade is `pi-omnigent install-dependencies --update`. `tests/upgrade-rehearsal.sh` is the repository's script (scenarios A and B); the other scenarios are copies of its helper section with more scenarios, and a package index that counts what it passes on; they are scratch only and not in the repository.

| run | result |
|---|---|
| `tests/upgrade-rehearsal.sh`, A and B (the table of the rehearsal section above has the details) | A 26 passed, 0 failed (old world 13 s, replacement 10 s); B 20 passed, 0 failed (a download that fails after the resolution: old environment file for file intact during and after, message names the download and says the old Omnigent is still installed and working); 2 minutes 5 s in all |
| **L**, a 0.2.18-like host as above, old world and replacement through the same counting index | old world in 31 s, 94 files, 153.9 MiB. The replacement: exit 0 in **20.7 s**, `upgrade.state` applied, maintenance guard ok, Omnigent 0.23.0, all 94 pins of the lock installed, nothing beside the environment under `uv/tools` (no aside copy), nothing new in `bin`; **4 files, 15.4 MiB** came over the network (`omnigent` 15.1 MiB and three small ones; the old lock differs from the new one in four pins); the uv cache grew 467 to 527 MiB; 8 checks passed |
| **H**, a host whose Omnigent was resolved afresh (the same, with `UPGRADE_OLD_RESOLUTION=fresh`; 1123 MiB, 47 of the 94 pins not at the locked version), the same index for both | exit 0 in **26.4 s**; **47 files, 142.0 MiB** compressed as downloaded (claude-agent-sdk 98.4 MiB, omnigent 15.1 MiB, zstandard 5.3 MiB, cryptography 4.5 MiB, sqlalchemy 4.5 MiB, uvloop 4.3 MiB); cache 545 to 945 MiB; all pins installed, no aside copy; 8 checks passed. The same kind of host with the replacement going through another index address than the one that built the old world, so that uv's cache, which is keyed by the address, could not be used (E): 94 files, 156.1 MiB in 26.6 s, 10 passed. A fresh resolution is not repeatable: the rehearsal section above counted 45 of the 94 pins differing earlier on the same day, and these runs 47 |
| **G1**, the network cut (HTTPS, HTTP and ALL proxy at a closed port, cold cache) | exit 1 after 8.5 s; "Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 6.7s: Connection refused (os error 111))"; reason `download-failed`; the old environment file for file as before, launcher unchanged |
| **G2**, the command killed (SIGKILL to its process group) during the download | no process left; the old environment intact; the next plain `install-dependencies` exit 0 with the old Omnigent working (the 10 minute back-off of the failed attempt applied), no aside copy |
| **G3**, killed 5.4 s after the start, the old copy set aside and the new one already built (journal `installing`) | the next plain run: step `recovery` `committed`, then a working 0.23.0, guard ok, no aside copy, the launcher links fine: the swap was completed |
| **G4**, the index killed when the aside copy appears, then `--update` (an explicit reinstall of the same release, because G3's next run had completed the swap) | exit 0 in 26.1 s, guard applied, 0.23.0, no aside copy: the offline install after the download needs no network. One check of the driver failed here (`upgrade.state` expected `applied`, none found): this run was an explicit reinstall after G3's next run had completed the swap, so the plugin had no upgrade to record; the expectation was wrong, not the plugin. G in all: 29 checks passed, 1 failed (that one) |
| **K3**, killed 0.4 s after the old copy was set aside (journal `installing`, a new tool directory begun beside it) | the first two plain runs answered `OPERATION_BUSY` for 4.7 s, because the killed command's processes were still defunct (see below); the third run: step `recovery` `restored`, then `update` `blocked` (the stored attempt is `rolled-back`, "an earlier replacement was interrupted", with the 6 hour back-off); the tool directory is the old one **file for file, mode and sha256 as before (7,993 entries)**, the launcher link is as it was, Omnigent 0.16.0 runs, no aside copy, no journal; then `install-dependencies --update` (which ignores the back-off): exit 0 in 9.8 s, 0.23.0, no aside copy; 9 checks passed |
| the same kind of kill, K (first run: 3.7 s after the start, the new tool directory 420 MiB big at the kill) | the next plain run answered `OPERATION_BUSY` and the rest of K's checks failed with it (8 passed, 3 failed); `--update` then restored and completed (steps `recovery` `restored`, `update` `started`, `completed`), ending with 0.23.0 and no aside copy |
| why the busy answers: `locked()` and `legacyLockAlive()` of the plugin's `src/common.mjs` (the same since `07690f8`, not part of this change), tried alone with the plugin's code | a lock owner killed with SIGKILL whose parent has not collected it yet is a zombie: `process.kill(pid, 0)` succeeds and the process-start time still matches, so the leftover lock directory counts as held (`{"busy":true}`); after the parent collects it, `{"ok":true}`. On this machine the orphans of a killed command are adopted by a long-running process of another session that collects them late (4 to 5 s in K3); where init or the caller collects at once the window is short. The plugin was not changed for it in that integration; its second fix round did change it (`c8213d3`: a lock whose owner was killed and not yet collected is free), and K is run against that build in the section on the integration of review round 2 below |

**The owned-acceptance pin chain and its suites.** The installer lock keeps its 51 rows (this integration adds no installer input: the new files are tests); `pluginSha256` moves from `916b3f2c...` to `d372920e...` (and to `b93c654b...` in review round 2), the lock's own hash and the constants of the controller and the driver follow (`SOURCE_LOCK_SHA`, `INSTALLER`), the installed plugin inventory is 45 members (43, plus the two files of the final plugin) and the component freeze is 36 rows (35, plus `tests/owned_suite_reaper.py`, the custody helper that six of its bound suites import). The tools were the ones that recomputed the chain for 0.2.18 and for the assembled 0.2.19 (outside the repository; nothing in the chain was edited by hand, except that the helper's name was added to the freeze's role list and to the handoff's, which the tools carry over as they find them). The label stays `AI_REVIEWED_OWNER_ACCEPTED_SOURCE_ONLY`, and neither "Last reviewed commit" nor the owner's acceptance sentence in `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` was touched: they are the record of the review of 0.2.18, and only the counts that the page states about the chain were corrected.

The six owned suites, with `/usr/bin/python3` 3.12.3 and `-B` (the Python of the Pi Agent virtual environment has no `os.pidfd_open`, and they fail with it), one at a time, under `umask 022`, **in a copy of the tracked files made under `umask 022`**: this machine's own `umask 002` makes every file of a checkout group-writable, and in such a checkout the suites fail with `SOURCE_INPUT_DRIFT` on all 51 rows of the installer lock (mode 664 or 775 against the recorded 644 or 755), whatever the change; CI's checkout is made under `umask 022` as the workflow says. `git status` of the work tree showed nothing new after any of the runs.

| suite | result |
|---|---|
| `tests/test_owned_native_acceptance.py` | 46 tests (17 to 29 s); all OK in 6 of 13 runs of the whole suite, and in the other 7 one or two tests failed with `TEARDOWN_UNCERTAIN` (time budgets, below) |
| `tests/test_owned_ci_authority.py` | 72 tests, 71 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (below) (37 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 45 tests (25 to 51 s); all OK in 6 of 8 runs, and in the other 2 tests failed for want of time (below) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` (departure, reproof, runtime P2) | 66 tests OK (25 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 23 tests OK (51 s) |

The suite that fails on purpose is the new check of the release gate (commit `8f60027`): `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` is the page that explains the label, and a release must not be built on a page written for the one before. Its title still says "Source authority of 0.2.18: who reviewed it, and what that does not cover" and its "Accepted by the repository owner on 2026-12-15" sentence names 0.2.18, so the check, which compares them with `VERSION` (0.2.19), reports both. That test is the gate's page check applied to the page that is in the tree: it fails, by design, for every commit whose review page is about another release than the one `VERSION` names, and passes once a page for that release is recorded and the chain is frozen again with it. A run of the suite in which only that test fails is not a defect of the suite; the record of a review is written by the reviews and the repository owner, not by the integration.

Time budgets. The process tests of these suites give the processes they start short budgets (a probe with a deadline of 0.1 s, waits of 3 s, a teardown bound of 3 s, a custody work budget of a few seconds), and on this machine, whose load average was 8 to 26 while they ran, some of them ran out of budget and failed with `TEARDOWN_UNCERTAIN` (the controller could not prove the process tree empty in time), `COMMAND_DEADLINE` or `CUSTODY_DEADLINE`. Whole-suite runs on clean copies of the final tree and of the commits before it: the native acceptance suite 13 runs, 6 of them OK; the failing tests were `test_version_probe_has_time_and_output_bounds` (5 runs; 1 of 12 runs of the test alone) and `test_command_failure_output_and_time_bounds`, its `sleep` case (4 runs; none of 8 runs alone). The process custody suite 8 runs, 6 of them OK; the failing tests were `test_parent_death_after_work_expiry_still_cleans_stubborn_tree` (2 runs: the child that the test starts reached its work deadline while it waited for a line) and, in the one run at a load average of about 26, `test_global_timeout_cleans_stubborn_child_and_keeps_failure_hold`, `test_known_work_expiry_still_allows_verified_stop_and_preserves_hold` and `test_real_detached_node_with_quoted_provisioned_path`. The other suites passed in every run (the CI authority suite with only its one test that fails on purpose, 5 runs; custody 5, lifecycle 5, suite reaper 5). The code under the failing tests is the same as in `3cc8977` (this integration changed two constants in the controller), no process of the tests was left behind after any failure, and the other tests of a suite passed in a run in which one failed. A quiet machine was not available, so how often the suites pass on a CI runner is not known; a failure of one of these tests with one of these three codes should be read as the load, not as a change of the chain, and the suite run again.

Re-run policy for the owned suites. A failed owned suite is read before it is run again. A failure of a process test with `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` or `CUSTODY_DEADLINE` is a time budget that a loaded machine missed: run the failed job again on its own (on GitHub, the job and not the whole workflow), and **record every failed run**, with its run id, the test and the code, in the pull request, so that the number of failures stays visible and a green run does not erase it. A second failure of the same test on the same commit holds the release: the load is then not an explanation that is enough, and the job is not run a third time to get a green one. **`CUSTODY_READ_BOUND` is a third kind: it comes from the machine, not from time and not from the commit.** The process custody of the suites reads `/proc/net/tcp` (`tests/owned_process_custody.py`: at most 2 MiB for one read of that file and, by default, 4 MiB for all the reads of one operation), so on a machine whose table of TCP sockets is large four tests of `tests/test_owned_native_acceptance.py` (`test_owned_listener_and_bounded_stop`, `test_http_total_deadline_rejects_slow_trickle`, `test_selected_pipeline_executes_closure_overlay_binding_before_owned_web_fixture` and `test_synthetic_composition_listener_rpc_state_restart_cleanup`) fail with it, on any commit and on every run, until the table is smaller. Measured on 2026-12-18: thousands of sockets in `TIME_WAIT` that other test runs had left on this machine made the table 1.19 MB, and the four tests failed twice in a row; 6,000 short loopback connections made on purpose gave 1.17 MB, and the same four failed; the same tree passed with the table at 0.2 MB and at 0.93 MB (4,500 connections). Before an owned suite is run by hand on a machine that other people or agents share, read `wc -c < /proc/net/tcp` (it has to be well under 1,000,000) and run the suite when it is: `TIME_WAIT` sockets are gone after 60 seconds. Record the size of the table with the failed run. The other five owned suites were not run with a large table. A GitHub runner's table is small, so there `CUSTODY_READ_BOUND` is a finding and not something to wait out. A failure with any other code (`SOURCE_INPUT_DRIFT`, `SOURCE_PIN_DRIFT`, `COMPONENT_BINDING`, `CHANGED_AFTER_REVIEW` and the like) is not about time, is never run again, and is a finding. The plugin's own tests are not run by this repository's CI: what this document lists for them was run by hand, and they count as passed in CI only where the plugin's repository shows a run for the bundled source commit.

What the suites found in the integration: the first refresh of the chain added the helper to the freeze's role list and to the closure of the handoff but not to the handoff's own role list, and `test_current_composition_binds_the_release_source` and `test_the_review_record_says_what_the_label_says` stopped at `COMPONENT_BINDING` (the controller requires the roles of the lock, the freeze and the handoff to be equal). The tool that recomputes the chain carries the handoff's roles over as they are and did not notice (its own check compares what it builds with what is committed, and both had the same gap); the handoff's list was corrected and the chain recomputed. After that the only failing test is the one above.

The controller's own `release COMMIT` command, run in a clean clone of the integrated commit made under `umask 022`, passes its identity checks (the label is operational, every bound byte and the pin chain match, the checkout is that commit and clean) and then holds with `REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19`, the same reason as the failing test. Past that check the next hold concerns the files changed since the commit that page names as the last reviewed one: over a hundred files differ from it, and the record may change five. Its code is no longer `CHANGED_AFTER_REVIEW`. At that point the controller read at most 4096 bytes of the output of a git command, and the list of the changed files is 4,330 bytes (3,769 bytes at the previous refresh of the chain), so a scratch run that only skipped the version check stopped with `GIT_IDENTITY`; with that bound lifted, as well, in a scratch copy of the controller's functions, it read `CHANGED_AFTER_REVIEW`. The release stops either way. The controller, a bound and reviewed file, was not changed for the misleading code in that integration; the section "Review round 2" below changes it (the bound is now 4 MiB, and a longer answer is the hold `GIT_OUTPUT_TOO_LARGE`), so that the same run now reads `CHANGED_AFTER_REVIEW`. The reviews of 0.2.19, when they are recorded, move the reviewed commit and shorten the list. Neither hold is cured by this branch, and neither should be. The six suites were also run on a clone of the last commit before the final refresh of the chain (that refresh moves only hashes), and no fixture process of the suites was left behind after any of the runs; the integrator's hand-over has those numbers.

Not run: macOS (no Mac: the Mac side of the replacement, where a host outlives Pi Web, `UV_LINK_MODE=clone`, and the macOS jobs), Windows and WSL2, a real Omnigent host or Pi Web restarting onto 0.23.0, a server, whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote, the 10 retention cases of the plugin's UI installer (they need a private PID namespace, which AppArmor refuses here), the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists; the time limits are estimates). Also not run, as in the sections before: the genuine Ubuntu acceptance (it runs on the pull request, not for a tag), bash 3.2 (there is none here), `tests/macos-installer.mjs`, the Docker UI installer test, `npm audit` and the plugin's server-contract run. Bytes "downloaded" depend on how they are counted: the figures above are what the index passed on (wheels, not their metadata), compressed, with the cache of this scratch folder as the cache of the host.

## Review round 2 of 0.2.19: the page's model pick within one deadline, the release gate's bound on Git's output, the wording about hash-locked requirements — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4; a reference Omnigent 0.23.0 install with its Python 3.12.3, used read only)

Written and run by an AI agent (a fixer of the workflow); no person has read the code or these results. Everything ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time, in a copy of the work tree made under `umask 022` (this machine's own `umask 002` makes the owned suites fail); `PA_TEST_NODE` was a copy of the Node 22.23.4 binary. The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no fixture process of the suites was left behind. **None of the new code ran against a real agy, a real tmux session, a test bed, a Mac or an Omnigent server**: it ran against fakes and, for the import and the handler's namespace, the real 0.23.0 package.

**K1, the page's model pick.** In an Antigravity conversation, picking another model on the page has to switch agy's model. The server forwards the pick to the runner as a `model_change` event and waits 20 s for the answer (`_TUI_INJECT_FORWARD_TIMEOUT_S`, `server/routes/_sessions/helpers.py`; the package's own Claude handler keeps to 18 s). A scratch run (not kept) of the package's own `WSTunnelTransport`, built the way the server builds the client for a runner, showed that a request's `timeout` is not enforced on that transport (a request of 0.5 s against a runner that never answers was still waiting after 3 s), so a runner that answers late is not cut off by the server at 20 s. The runner's handler of the candidate ran `agy models` (12 s limit, 60 s cache), asked the server for the session's labels (no limit of its own), called `inject_model_command` (5 s to find the terminal, 5 s for the list, 5 s for the answer, typing, up to 2.5 s to take the text out; 17.5 s by the review's estimate, not measured), and only then reported the model to the server (5 s) and answered: more than 30 s in the worst case by those figures. Now:

| | the candidate | now |
|---|---|---|
| the catalog | a switch ran `agy models` whenever the last listing was older than 60 s (12 s limit, no single flight, a wait that did not look at the time left) | one catalog per process for 300 s, **shared** by the page's model-options request and the switch (the runner of a conversation serves both); one run of `agy models` for any number of callers (single flight); on a miss it runs with the time that is left less 6 s; a failure is never cached; a caller that runs out of time gets `antigravity_native_model_list_timeout` and the run goes on and fills the cache |
| the deadline | none; three waits of 5 s | one of 14 s from the request; every wait gets the smaller of its own limit and the time that is left; `inject_model_command` takes `deadline=` and stops by it: it types only when 5.5 s are left, presses Enter only when 4.5 s are left, always keeps 2.5 s to take the text out; its tmux calls run with the time that is left (`subprocess.run(..., timeout=...)`) and not with the 10 s of the helpers |
| the answer | after the report to the server (5 s) | before it: the report (`external_model_change`, with the fallback `session.model` publish when it fails) runs in a background task |
| a call that does not return | the request hangs until it returns (the server's 20 s is not enforced on the tunnel), and a second pick can type into the terminal again | the handler answers at the deadline plus 1 s (15 s at the very worst) with 503 `antigravity_native_model_timeout` and keeps a marker for the conversation until the thread is over: a second request gets 409 `antigravity_native_model_change_in_progress` |
| the reasons | the generic 503 for a failed `agy models`, for the labels and for every error that is not one of the function's | 503 and 409 with the codes and details of `docs/OMNIGENT-PATCHES.md`, among them one for each of the three ways the time can run out (nothing typed; typed and taken out; Enter sent and the command perhaps applied) |

`docs/OMNIGENT-PATCHES.md` now says what the page shows in each case, read from the 0.23.0 package and **not run against any server**: the status and the detail of a refusal reach the person inside the server's own sentence ("The terminal was not switched to <model>: the runner returned status <N> (<detail>). It is still running on its previous model."), the error code does not (it is in the server's log), and that last sentence is untrue after a wrong model, a command that may still apply, and a call that did not return, so those details say so themselves. The rollback of the pick and the generic 503 happen for a conversation bound to a host, which is what this host's conversations are, and for another one only when it has its own inference setup. `docs/RELEASE-PREPARATION.md` has one sentence about it.

What the new tests run (`tests/omnigent-agy-model-switch-patch.sh`, section H, three scripts, and section I on the real package):

| script | what it does | result |
|---|---|---|
| `inject_model_command` on a fake agy terminal and a **fake clock** | the earlier scenarios, and a terminal that is slow to advertise, a list and an answer that come late, a tmux call that hangs at the first call, at the typing, at Enter and at every look, a deadline too short to type or to press Enter, and a sweep of 1080 combinations of deadline, terminal speed and tmux speed, none of which may end after the deadline, give a reason that is not true of what was typed, or leave the command in the box without saying so; the text of 2026-12-17, kept in `tests/fixtures/agy-inject-model-command.2026-12-17.py`, is the control | prints `ok (135 scenarios and a sweep of 1080 combinations of deadline, terminal and tmux speed; the control of 2026-12-17 is caught by 70 of 135 scenarios and by the sweep)` |
| the runner's handler, cut out of the patched `native_controls.py` with stand-ins for what it uses, and together with the real function on a fake terminal on the real clock | the overall deadline for a slow `agy models`, a slow terminal and a slow answer; the answer before the report to the server (a report that never returns does not delay it, and the fallback publish is kept); a catalog that is known costs no `agy models`; one change at a time; a call that does not return; every refusal's status, code and `waiting_on_person`; three whole-chain runs, one of them with the shipped constants: a call that does not return is answered at about 15 s (accepted between 14.5 and 15.5 s), a 7.5 s `agy models` and a terminal that does not answer are answered at about 14 s (accepted between 13.5 and 15 s) | prints `ok (107 answers checked in 36 scenarios and three whole-chain runs on the real clock)` (about 25 to 30 s, most of it the run with the shipped constants) |
| `models.py` against a fake `agy models` | the 1.5.25 sample, escape codes, bad rows, duplicates, errors; the cache (hit, miss, time to live at the edge, copies, keyed by binary); single flight with five callers; a caller that runs out of time while the run goes on; a failure shared by three callers and not cached; a stale run; no thread to run it in | prints `ok` (53 check statements, some of them run for several inputs) |
| section I: the same scripts on a patched copy of the **real** 0.23.0 package (read only, copied) | `inject_model_command` on the real module; the handler in the namespace of the real `native_controls` (real `JSONResponse`, `Response`, `httpx`, `asyncio`, logger); `models.py` with only `agy_binary_path` replaced; the import of `runner.app`, `host.connect`, `native_controls`, `model_option_routes`, `bridge` and `models` | the four PASS lines of section I: the import, the function on 135 scenarios and the sweep, the handler on 107 answers in 36 scenarios and three whole-chain runs, and `models.py` |

The handler and the function also get a symtable check: every name they use is a name of `build_native_controls()` (a parameter or a local), a module-level name of `native_controls.py`, or a builtin, and every free name of the function exists in `bridge.py`.

By hand, deliberate changes to the new code, each tried against the tests (this is not part of CI): 18 to `inject_model_command` (17 caught; the one that survived removes a clamp that keeps a negative number of seconds out of a message, which a terminal cannot cause), 13 to the handler (13 caught) and 12 to `models.py` (10 caught at the first run; the two survivors, a cache hit that handed out the cached rows themselves and an `agy models` limit of 60 s instead of 12 s, each got a check and are caught now). An earlier batch of the function's changes also found that typing could use the 2.5 s kept for taking the text out; two scenarios now catch that.

**K3, the release gate's bound on Git's output.** `git()` in `scripts/owned-ubuntu-acceptance-ci.py` accepted at most 4096 bytes, and the list of files changed since the last reviewed commit is 4,330 bytes (116 files), so the release hold read `GIT_IDENTITY`, which names neither the files nor the cause. It now accepts up to `GIT_OUTPUT_MAXIMUM`, 4 MiB; a failing Git is still `GIT_IDENTITY`; a longer answer is `GIT_OUTPUT_TOO_LARGE: `git <command>` printed N bytes, and this check reads at most M.` Four tests were added to `tests/test_owned_ci_authority.py` (76 tests in the file now, 72 before): 116 files of 53 bytes each (6,264 bytes of names, longer than the old limit) changed after the review hold with `CHANGED_AFTER_REVIEW` and not `GIT_IDENTITY`, in two variants; a long list of dirty files holds with `DIRTY_CHECKOUT`; `git()` accepts exactly the bound and refuses one byte more with the text above, and a failing Git is still `GIT_IDENTITY`; and the whole `release` route with the bound set below the list holds with the new code. Against the old `git()` put back in a scratch copy, all four fail (as intended); the one test that fails on purpose, `test_the_review_page_is_about_the_release_that_version_names`, still does (the review record is written at release time). The controller is a bound file, so the pin chain was refreshed (below).

**K4, the wording.** `rootfs/bin/pi-agent-env.sh` said "hash-locked requirements" in the comment before `PI_OMNIGENT_UV_CONSTRAINTS`, while the lock is passed to uv as `--constraints`, which pins versions and verifies no hash. It now says that the lock has hashes, that `--constraints` does not check them, and that the hashes are checked by the omnigent stage's own `uv pip sync --require-hashes` and by the plugin's download before it replaces an Omnigent it already manages. The same statement was in the headers of `rootfs/bin/omnigent-plugin-darwin-patch.mjs` and `rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs` (and in the 3-line comment each of them inserts into the plugin, which `tests/model-options-hook.sh` compares byte for byte) and in the docstring of `pinned_omnigent` in `rootfs/bin/pi-agent-resume.py`; all four are corrected. Left as they were because they are accurate: `install.sh`, `tests/ci-real-environment.sh`, `docs/MACOS-INSTALLER-CI.md`, the header of `vendor/omnigent-requirements.lock`, `README.md`, the sections of this file and `docs/OPERATIONS-GOTCHAS.md` that say that the omnigent stage checks hashes.

**Suites**, one at a time, `/usr/bin/python3` 3.12.3 with `-B`; *without* is `PA_TEST_REQUIRE_REAL=0` and no real package, *reference* the read-only Omnigent 0.23.0 reference install's Python and site-packages as in the table of the section above (no install home, no Pi CLI):

| suite | without | reference |
|---|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` | 75 passed, 1 SKIP line (74 before) | 79 passed (78 before) |
| `tests/omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) |
| `tests/omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) |
| `tests/omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) |
| `tests/test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, 1 skipped (layer G, the Pi CLI) |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | | 107 passed · 35 passed (`PA_TEST_OFFLINE=1`) |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`, sections A to C) | 27 passed, 2 SKIP lines | |
| `tests/model-options-hook.sh` (the pinned plugin 0.3.45 and paseo 0.1.29 archives) | 66 passed | |
| `tests/resume-no-proc.sh` · `python3 -B -m unittest discover -s tests -p test_local_resume.py` | | 13 passed (it needs a Python with httpx and PyYAML: the reference Python) · 38 OK |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` | 16 passed · 38 passed | |
| `tests/native-maintenance-consumers.test.py` · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK (in the work tree itself: one of its tests runs `git show` on an earlier commit, and fails in a copy without the repository) · 60 checks, none failed | |
| `tests/host-name.sh` (no omnigent package: layer K skips) · `tests/installer-rerun.sh` | 188 passed, 1 SKIP line · 31 passed with the pinned uv 0.12.10 (30 passed and 1 SKIP line without it) | |
| `tests/disk-preflight.sh` · `tests/cli-wrappers.sh` · `tests/macos-ci-isolation.sh` | 90 passed · 37 passed · "PASS (portable fixture only)" | |
| `tests/node-sha256.sh` · `tests/agy-wrapper-argv0.sh` · `tests/pi-wrapper-session-home.sh` | 52 PASS lines, none failed · 10 passed · 12 passed | |
| `python3 -B tests/test_unshare_omnigent.py` · `node --test tests/pi-agent-doctor.test.mjs` | 19 OK · 32 pass | |
| `tests/antigravity-installer.sh` (`PA_TEST_OFFLINE=1`) · `tests/test_release_packages.py` · `node --test tests/artifact-manifest.test.mjs` | "tests passed" (no count printed) · 7 OK · 26 pass | |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` · `node --test tests/agy-session-helper.test.mjs` | 56 pass · 99 passed · 13 pass (81 s) | |
| `tests/test_owned_ci_authority.py`, in a copy with the chain refrozen (below) | 76 tests, 75 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (72 tests before) | |
| `tests/test_owned_native_acceptance.py` · `test_owned_process_custody.py` · `test_owned_custody_*.py` · `test_owned_proc_lifecycle.py` · `tests/test_owned_suite_reaper.py` | 46 OK (22 s) · 45 tests, OK in 2 of 5 runs, see below · 66 OK (27 s) · 21 OK (3 s) · 23 OK (56 s) | |
| `tests/omnigent-pin-consistency.sh` | 7 passed, 0 failed | |

The process-custody suite is the one that ran out of time: under this machine's load (12 to 18 while it ran, mostly other people's work), all 45 of its tests were OK in 2 of 5 runs of my copy and in 1 of 3 runs of the unmodified candidate (`237aad2`, a copy made the same way); every other run had one test of the detached-custody class stop on a short budget of its own (`COMMAND_DEADLINE`, or the child's report of the same hold), a different test each time, as the section above records for this suite.

Static checks: `git diff --check` (no output), `bash -n` on the three model-switch, apply and composition suites and on `pi-agent-env.sh`, `ast.parse` on the patch, `pi-agent-resume.py`, the controller and `tests/test_owned_ci_authority.py`, `node --check` on the two plugin patch scripts: all clean.

**The owned-acceptance pin chain**, refreshed with `refreeze-again.sh` of the integrator (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode), no `--add` (no new installer input): `members.py`: 45 installed plugin members, 1 changed (`src/installer.mjs`, because both plugin patch scripts changed); `regen.py installer --write`: 51 installer rows, 5 changed (`rootfs/bin/omnigent-agy-model-switch-patch.py`, `rootfs/bin/omnigent-plugin-darwin-patch.mjs`, `rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs`, `rootfs/bin/pi-agent-env.sh`, `rootfs/bin/pi-agent-resume.py`), none added; the lock's own hash moved and with it the constants `INSTALLER` (in the controller) and `SOURCE_LOCK_SHA` (in `tests/owned_native_acceptance.py`); `regen.py chain --write`: 36 component rows, 4 changed (the controller, `tests/owned_native_acceptance.py`, `tests/test_owned_ci_authority.py` and this file), the freeze, the archive (36 members), the handoff and the CI lock rebuilt; check mode: the committed lock equals the rebuilt one, and freeze, archive, handoff and CI lock equal what is committed. No hash was written by hand. `tests/omnigent-pin-consistency.sh` and the owned suites above ran after it, in a copy refrozen the same way.

**Not run.** A real agy (any version), a real tmux session, the 0.23.0 test bed, an Omnigent server (the production one or any other), the page, macOS and its jobs, Windows and WSL2, the Pi CLI layer G of the model-options test, the `real` column of the counts table (it needs the live tree), a human review. Also not run: `tests/macos-installer.mjs` and sections D and E of `tests/intel-mac.sh` (they need a Mac, an Intel Mac and the network), the genuine-CI job of the owned acceptance (it runs on GitHub), and the rest of the matrix of the section above that this round's changes do not reach (the shared-runtime archive suites, which need `npm ci` and the Pi Web repository over the network; `tests/upgrade-rehearsal.sh`, which needs the real uv and PyPI; the plugin's own suites, whose repository was not touched; `tests/ci-real-environment.sh`).

**Open.** (1) The new model-switch code has never run against a real agy: the next step is the 0.23.0 test bed, with a server that has a model menu, for a cold `agy models`, a pick while agy is busy, with text in the input box, with a narrow pane, and for the time the whole thing takes. Until then "the page's model pick switches agy's model" is shown with fakes only. (2) What the page shows in each case is read in the 0.23.0 package; the server that the owner runs adds its own page and routes and was not read. (3) A scratch run showed that the package's tunnel does not enforce a request's timeout, so a runner that does not answer at all would be waited for beyond the server's 20 s; the runner is built to answer within 15 s and the handler does so in the tests with fakes, but that is only as good as its event loop. (4) Each process keeps its own catalog: the runner of a conversation serves the menu and the switch from one, the host's own answer has another, so a cold start can run `agy models` twice. (5) One deliberate change of the function (a clamp on a number of seconds in a message) is not caught by any test; it cannot be reached by a terminal. (6) The owned suites give short budgets to the processes they start; on a loaded machine one or two of their tests can fail for want of time, and a repeat decides (see the section above). (7) `test_the_review_page_is_about_the_release_that_version_names` fails on purpose until the review record is written at release time.

## Integration of review round 2 of 0.2.19: the kit's fixes merged, the plugin build of source commit c8213d3 (a killed command's lock is free), and the retest — 2026-12-18 (Linux x86_64, bash 5.2.21, Python 3.12.3, Node 22.23.4, uv 0.12.10; a reference Omnigent 0.23.0 install used read only)

Written and run by an AI agent (the integrator of the workflow); no person has read the code or these results. Everything ran in scratch folders under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time (builds apart), in clean clones made under `umask 022`; the Node 22.23.4 and uv 0.12.10 binaries that ran were copies made for it. The live Pi Agent installation, its host, Pi Web and every server of the owner were neither started, stopped, written to nor tested against, and nothing of the runs was left behind (no process, no scratch folder). The machine was shared: its load average was 6.7 to 16.9 while the suites ran, most of it other sessions' work.

**Merged.** `wip/0219-fix2` (head `bb99148`: the page's model pick within one deadline, the release gate's 4 MiB bound on Git's output, the wording about `--constraints`) into the release line (`237aad2`) with a merge commit, `d5f1add`; no conflict (19 files, 1,800 lines added, 403 removed). Nothing of the series was rewritten.

**The plugin build, vendored.** The plugin's second fix round (branch `wip/omnigent-0.23.0`, head `c8213d3133339312c34ddab1fffa31d2326e4241`, local and not pushed) changed `src/common.mjs`, `bin/install-ui.mjs` and `src/omnigent.py` (K2): a lock whose owner was killed and has not been collected by its parent (a defunct process, state Z) is free, in the operation lock, in the lock of the UI installer and in the host receipt of the Python adapter. `0.3.45-antigravity.0` was vendored again, so the version string still does not tell the builds apart; the hash does:

| | before (`0aac105`) | now (`c8213d3`) |
|---|---|---|
| bytes · sha256 | 354,326 · `d372920e3d22ce4ecf948df4c9be34413ddaf7fd0a0c769dc51c62775acb23ca` | 358,282 · `b93c654bd9765068756635a75ba4999a367aa2276bd0574f599d7a82b8800154` |
| members | 42 | the same 42; five differ: `CHANGELOG.md`, `bin/install-ui.mjs`, `docs/maintenance-preservation.md`, `src/common.mjs`, `src/omnigent.py`; none added or removed |

Rebuilt here before it was accepted: `git archive` of the commit made under `umask 022`, `npm pack --ignore-scripts --offline`, with copies of the Node 22.23.4 and npm 10.9.9 of the live installation, under `env -i`. `c8213d3` built twice gives the same file twice, byte for byte the one the plugin's fixer made; the same recipe on `0aac105` gives the file that was vendored before (`d372920e...`), so the recipe is the one that made the earlier archive. Only `package/bin/cli.mjs` is executable, uid and gid are 0, every mtime is 499162500, nothing from `tests/` is in it. Its `combined.adapter.patch` hashes to `PIN_OMNIGENT_UI_SHA256` (`773df5e6...`), and `scripts/stage-frozen-packages.py candidate-packages DIR` stages the three archives, the plugin with `b93c654b...`. The places that named the old hash or commit now name this one: `lib/pins.sh`, `candidate-packages/manifest.json` (hash, source commit and status text), `PLUGIN_SHA` in `scripts/owned-ubuntu-acceptance-ci.py` and in `tests/owned_native_acceptance.py`, `tests/artifact-manifest.test.mjs`, `docs/OWNED-NATIVE-ACCEPTANCE.md`, `docs/RELEASE-PREPARATION.md`, and comments in `docs/OPERATIONS-GOTCHAS.md`, `README.md`, `tests/test_local_resume.py`, `tests/upgrade-rehearsal.sh` and `.github/workflows/deployment-ci.yml`.

**The kit's matrix** (every suite that the sections above list and that `deployment-ci.yml` runs), in the *real* environment that CI builds and requires: `bash tests/ci-real-environment.sh` (Omnigent 0.23.0 by hash from the lock, psutil 7.2.2, httpx 0.28.1, PyYAML 6.0.3, the pinned uv; 26 s) and `--pi-sdk` over a scratch copy of the live Pi Web tree (Pi 1.4.0 CLI), `PA_TEST_REQUIRE_REAL=1`, `PA_TEST_OFFLINE=1`. 33 runs, 11 minutes in all, every exit status 0, `git status` of the clone clean after each:

| suite | result |
|---|---|
| `python3 -B -m unittest discover -s tests -p test_local_resume.py` · `tests/test_unshare_omnigent.py` | 38 OK · 19 OK |
| `node --test tests/artifact-manifest.test.mjs` · `tests/test_release_packages.py` · `scripts/stage-frozen-packages.py candidate-packages DIR` | 26 pass · 7 OK · three archives staged, the plugin `b93c654b...` |
| `node --test tests/pi-web-rotate-preview.test.mjs` · `tests/pi-web-start-rotation.sh` | 56 pass · 99 passed |
| `tests/native-maintenance-consumers.test.py` (in a clone, which has the history) · `node tests/plugin-patch-coverage.mjs --root .` | 9 OK · 60 checks, none failed |
| `tests/antigravity-installer.sh` · `tests/node-sha256.sh` | "tests passed" (no count) · 52 PASS lines, none failed |
| `tests/model-options-hook.sh` · `tests/resume-no-proc.sh` · `tests/installer-rerun.sh` | 66 · 13 · 31 passed |
| `tests/intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines (uv and PyPI are not looked for offline; section E needs an Intel Mac) |
| `tests/host-name.sh` | 194 passed |
| `tests/omnigent-fresh-install.sh` · `tests/omnigent-upgrade-report.sh` · `tests/omnigent-pin-consistency.sh` | 16 · 38 · 7 passed |
| `node --test tests/pi-agent-doctor.test.mjs` · `tests/disk-preflight.sh` · `tests/macos-ci-isolation.sh` · `tests/cli-wrappers.sh` | 32 pass · 90 passed · "PASS (portable fixture only)" · 37 passed |
| `tests/omnigent-agy-onboarding-patch.sh` · `python3 -B tests/test_omnigent_model_options_patch.py` · `tests/omnigent-agy-model-switch-patch.sh` | 85 passed · 50 OK, none skipped · 79 passed (140 s) |
| `tests/omnigent-agy-rpc-port-patch.sh` · `tests/omnigent-agy-instructions-patch.sh` | 129 passed · 254 passed |
| `tests/omnigent-apply-patches.sh` · `tests/omnigent-patch-composition.sh` | 107 passed · 35 passed |
| `tests/agy-wrapper-argv0.sh` · `node --test tests/agy-session-helper.test.mjs` · `tests/pi-wrapper-session-home.sh` | 10 passed · 13 pass (80 s) · 12 passed |

None of these counts differs from the section above or from review round 2's (the model-switch suite's 79 is the figure of round 2's *reference* column, now also the *real* one). With the real environment each suite requires its layers and none printed a SKIP, apart from the two Intel-Mac lines of `intel-mac.sh`.

**Counts by environment**, as in the section above: *without* (a Python 3.12.3 venv with only `httpx==0.28.1` and `PyYAML==6.0.3`, `PA_TEST_REQUIRE_REAL=0`), *reference* (the read-only reference install's Python and site-packages as `PA_TEST_OMNIGENT_PYTHON`, `PA_TEST_REAL_PYTHON`, `PA_TEST_PYTHON`, `OMNIGENT_023_PYTHON`, `PA_TEST_OMNIGENT_SP` and `OMNIGENT_023_SITE_PACKAGES`, no install home, the Pi 1.4.0 CLI of the scratch Pi Web copy as `W0219_PI_CLI_JS` with a scratch copy of Node as `W0219_PI_NODE`), *real* (above). `installer-rerun.sh` has the pinned uv in all three columns (without it 30 passed and 1 SKIP line):

| suite | without | reference | real |
|---|---|---|---|
| `omnigent-agy-model-switch-patch.sh` | 75 passed, 1 SKIP line | 79 passed | 79 passed |
| `omnigent-agy-rpc-port-patch.sh` | 119 passed, 2 SKIP lines | 128 passed, 1 SKIP line (no install home) | 129 passed |
| `omnigent-agy-instructions-patch.sh` | 242 passed, 2 SKIP lines | 253 passed, 1 SKIP line (no install home) | 254 passed |
| `omnigent-agy-onboarding-patch.sh` | 82 passed, 1 SKIP line | 82 passed, 1 SKIP line (no install home) | 85 passed |
| `test_omnigent_model_options_patch.py` | 50 tests OK, 4 skipped (layers F and G) | 50 tests OK, none skipped | 50 tests OK, none skipped |
| `host-name.sh` | 188 passed, 1 SKIP line | 194 passed | 194 passed |
| `installer-rerun.sh` | 31 passed | 31 passed | 31 passed |
| `resume-no-proc.sh` | 13 passed | 13 passed | 13 passed |
| `intel-mac.sh` (`PA_TEST_OFFLINE=1`) | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines | 27 passed, 2 SKIP lines |
| `intel-mac.sh` with the network and the real uv | | | 33 passed, 1 SKIP line (section E needs an Intel Mac) |

**The plugin's own suites at `c8213d3`**, from a clean clone of that commit made under `umask 022` (the plugin's repository was only read), with what the plugin's CI builds: `uv venv` and `uv pip install omnigent==0.23.0` with the pinned uv, `src/native-maintenance/apply_maintenance_patch.py --strict` and `src/maintenance_preservation.py` on it, `PI_OMNIGENT_REQUIRE_SDK=1`, `PI_OMNIGENT_BIN`, `PI_OMNIGENT_PYTHON` and `PI_OMNIGENT_TEST_PYTHON` naming it, `PI_TEST_UV` the pinned uv, the plugin's own dev dependencies (Pi 1.1.0, typebox) as `node_modules`:

| suite | result |
|---|---|
| `node bin/check.mjs` | passed |
| `test_native_guard_behaviour.py` · `test_omnigent_contract.py` (against the real 0.23.0) | 6 OK · 6 OK |
| `node bin/test-python.mjs` | 172 tests OK |
| `node --test --test-concurrency=2` over the 21 files of `tests/*.test.mjs` except the UI installer's | 436 tests, 435 pass, 0 fail, 1 skipped (the SDK 1.4 consumer test, which needs a Pi Web fixture), 216 s |
| `tests/sdk14-consumer.test.mjs` with the scratch Pi Web copy (Pi 1.4.0) as `PI_OMNIGENT_TEST_WEB` | 1 pass |
| `tests/replace-uv.test.mjs` (the replacement against the real uv and a fake index) | 12 pass |
| `tests/ui-installer.test.mjs` | 63 tests, 53 pass, **10 fail** |
| `tests/server-contract/run.py --expect-sdk-version 0.23.0 --expect-server-version 0.23.0` (a real local Omnigent 0.23.0 server and the adapter, no model; the earlier sections listed it as not run) | 11 steps ok, 105 s |

All together the node suites are 499 tests: 489 pass, 10 fail, none skipped when the SDK 1.4 test has its fixture. The 10 are the retention-cleanup cases of `tests/ui-installer.test.mjs` ("positive retention tests require an observable PID namespace": this user cannot read `/proc/1/cwd`, so the plugin declines to clean up). The same 10 tests (by name) fail on the build before: `tests/ui-installer.test.mjs` run on a clean clone of `0aac105` the same way gives 62 tests, 52 pass, 10 fail; the one test that `c8213d3` adds there passes. A first run of the whole list failed two things for want of care with the environment and not of the code, and is not counted: with the SDK's `bin` folder first on `PATH`, `uv python find 3.12` answered with the SDK's own Python, the lab of the replacement test then had an `omnigent` on its `PATH`, and its test "with no Omnigent installed yet" found one installed and failed on the guard stand-in; and the server contract, started with `python3`, took `sys.executable` for another name than the console script's shebang and held with `MAINTENANCE_PRESERVATION_REQUIRED` (`unsupported-python-console-script`). With the folder off `PATH` and the contract started as `<sdk>/bin/python`, as CI does, both pass.

**The replacement, run with the real uv 0.12.10 and the real PyPI**, as in the section above (the old world is what a 0.2.18 host has: the files of `v0.2.18`, plugin `0.3.44-antigravity.0` from `1c49d2a`, Omnigent 0.16.0 installed by that plugin's own `pi-omnigent install-dependencies`, 966 MiB; the new world is this tree's `rootfs/bin`, the lock and the pinned plugin, `c8213d3`; the upgrade is `pi-omnigent install-dependencies --update`). `tests/upgrade-rehearsal.sh` is the repository's script (A and B). G1 to G4 and K are copies of its helper section with more scenarios, written again for this run and, like the earlier ones, **scratch only and not in the repository**; K needs a parent that kills the command and does not collect it, a small Python helper that starts the command in a session of its own, sends SIGKILL to its process group at a chosen moment and then does not `wait()` for 90 seconds, so that the killed process stays a zombie (state Z in `/proc`) for as long as a busy parent would leave it.

| run | result |
|---|---|
| `tests/upgrade-rehearsal.sh`, A and B in one invocation | A **26 passed**, 0 failed (old world 19 s, replacement 16 s); B **20 passed**, 0 failed (the wheel of omnigent 0.23.0 refused with a 404 after the 20 s stall; the old environment file for file as before, 7,993 entries, during and after; the command failed after 27 s with status 1 and said "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (... 404 Not Found ...)"; the retry against the healthy index ended with 0.23.0, the guard ok and nothing beside the environment); 122 s in all |
| **G1**, the network cut (HTTPS, HTTP and ALL proxy at a closed port, uv cache removed) | 21 passed. Exit 1 after 6 s: "Omnigent 0.16.0 is still installed and working. Downloading 0.23.0 failed before anything was changed (Request failed after 3 retries in 3.9s: Connection refused (os error 111))", the stored attempt `pending`, reason `download-failed`; the old environment file for file (7,993 entries), the launcher unchanged, nothing beside it; the retry with the network: exit 0, 0.23.0, all 94 pins, guard verified |
| **G2**, SIGKILL to the whole process group while the download is held back | 21 passed. Killed 5 s after the start (status 137), no process of the group left, the old environment file for file, no journal and no attempt record (nothing had been moved). The next plain `install-dependencies`: exit 0, steps `update started` and `update completed`, 0.23.0 with the guard verified, nothing beside the environment; an explicit `--update` after it: 0.23.0 again, ok. (The earlier scratch run of this scenario, in the section above, saw the 10 minute back-off of a recorded failed attempt on the next plain run; this run left no record and was not held back, and I did not look into the difference.) |
| **G3**, SIGKILL when the old copy is aside and uv has written the receipt of the new one | 14 passed. Killed 8 s after the start, the aside copy present, journal phase `installing`, 0.23.0 in the tool directory; the next plain run: step `recovery` `committed`, 0.23.0, guard verified, no aside copy, no stray 0.16.0, the launcher links fine; a further run: exit 0, `changed` false |
| **G4**, the index stopped when the aside copy appears (21 s after the start, 283 requests logged by then), an `--update` that was running | 13 passed. Exit 0 after 31 s, `upgrade.state` applied from 0.16.0 to 0.23.0, guard ok, 0.23.0, no aside copy: the offline install after the download needs nothing from the network |
| **K**, SIGKILL 1.0 s after the old copy was set aside (5 s after the start, journal `installing`); the killed command stays a zombie for 90 s | **29 passed.** The killed lock owner (the command's own pid) was in state `Z` when the first plain run started and still when it ended. The first plain run: exit 0 after 2 s, **no `OPERATION_BUSY`**, steps `recovery` `restored` and `update` `blocked` (the stored attempt is `rolled-back`, "an earlier replacement was interrupted", the 6 hour back-off); the tool directory is the old one **file for file, mode and sha256 as before (7,993 entries)**, Omnigent 0.16.0 runs, the launcher is as it was, no aside copy. The zombie went when its parent ended; a second plain run: `update` `blocked`, nothing changed; then `install-dependencies --update` (which ignores the back-off): exit 0, 0.23.0, 94 pins, guard verified, no aside copy; 175 s in all |
| **K, the control**: the same with the archive of `0aac105` (`d372920e...`, rehearsed as `UPGRADE_NEW_PLUGIN_TGZ`), the zombie held for 60 s, the checks turned around | 24 passed in the polarity of the control: the first plain run answered **`OPERATION_BUSY`** (status 1 after 1 s, no step) with the old copy still beside the tool directory and the owner still a zombie; after the zombie was gone the next run: `recovery` `restored`, `update` `blocked`, the old environment file for file; `--update`: 0.23.0. So the new build changes exactly the answer that K tests |

Not changed by it, and as before: the replacement is one step with the restart of Pi Web on Linux (`docs/OPERATIONS-GOTCHAS.md`), and a host that outlives Pi Web is not covered.

**The owned-acceptance pin chain.** Refreshed twice with the tools of the integrator (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode; no `--add`, no installer input was added; a small wrapper reads the old lock identity before the plugin hash of the lock is changed, and takes the new hash from the archive that `lib/pins.sh` names after checking that the pin equals the archive). First, for the vendoring: `pluginSha256` `d372920e...` to `b93c654b...`; `members.py`: 45 installed plugin members, 6 changed (`CHANGELOG.md`, `bin/install-ui.mjs`, `docs/maintenance-preservation.md`, `src/common.mjs`, `src/omnigent.py` and `src/omnigent.py.orig`, the pristine copy that the kit's host-name patch keeps); `regen.py installer --write`: 51 installer rows, 3 changed (`candidate-packages/manifest.json`, the plugin archive, `lib/pins.sh`); the lock's identity is now `sha256=35f6c9a7e857f5b83a53a3010c3a2e98a514440dfe048928cd914489447e4c96`, 20,550 bytes, 51 rows, in `INSTALLER` and `SOURCE_LOCK_SHA`; `regen.py chain --write`: 36 component rows, 5 changed (the workflow, `docs/OWNED-NATIVE-ACCEPTANCE.md`, the controller, `tests/artifact-manifest.test.mjs`, `tests/owned_native_acceptance.py`), the freeze, the archive (36 members), the handoff and the CI lock rebuilt. Second, after the last change of this file: only the row of `docs/TESTING.md` changes (the lock is the same, as no installer input is a document). Check mode after each: the committed lock equals the rebuilt one, and the freeze, the archive, the handoff and the CI lock equal what is committed. No hash was written by hand. The owned suites below ran after the first refresh and again after the second.

**The six owned suites**, `/usr/bin/python3` 3.12.3 with `-B`, one at a time, `umask 022`, `env -i`, in a clean clone made under `umask 022` (this machine's own `umask 002` makes them fail with `SOURCE_INPUT_DRIFT`), load average 7.0 to 9.3 while they ran:

| suite | result |
|---|---|
| `tests/test_owned_native_acceptance.py` | 46 tests OK (17 s) |
| `tests/test_owned_ci_authority.py` | 76 tests (72 in the section above, plus the four of K3), 75 OK and **1 failing on purpose**: `test_the_review_page_is_about_the_release_that_version_names` (36 s) |
| `-m unittest discover -s tests -p test_owned_process_custody.py` | 45 tests OK (24 s) |
| `-m unittest discover -s tests -p 'test_owned_custody_*.py'` | 66 tests OK (24 s) |
| `-m unittest discover -s tests -p test_owned_proc_lifecycle.py` | 21 tests OK (3 s) |
| `tests/test_owned_suite_reaper.py` | 23 tests OK (51 s) |

Each ran once and none needed a repeat; at the load of this run the time budgets of the process tests held (the sections above record `TEARDOWN_UNCERTAIN`, `COMMAND_DEADLINE` and `CUSTODY_DEADLINE` failures of the same suites at a load average of 8 to 26, so a failure of that kind on a busier machine says nothing about the code). The one failing test is the review-page check of the section above, and it fails for the reason given there.

**The controller's `release COMMIT`** in a clean clone of the commit made under `umask 022`: the identity checks pass (the label, every bound byte, the pin chain, the checkout is that commit and clean) and then it holds, exit status 1, with exactly

```
HOLD: release: REVIEW_PAGE_NOT_FOR_THIS_VERSION: docs/OWNED-DRAFT-AUTHORITY-REVIEW.md is not about 0.2.19, the release that VERSION names: its title "Source authority of 0.2.18: who reviewed it, and what that does not cover" does not name 0.2.19; its "Accepted by the repository owner on 2026-12-15" sentence does not name 0.2.19. It was written for another release. Rewrite its title and its "Accepted by the repository owner" sentence for 0.2.19, freeze again, and only then build the tag.
```

as the section above predicted: the review record is written at release time, not by the integration. With the version check taken out in a scratch process (the controller's `review_page_problems` replaced, nothing written), the next hold is `CHANGED_AFTER_REVIEW`: 116 files changed since the commit that the page names, a list of 4,330 bytes, which the controller of the earlier round could not read (it stopped with `GIT_IDENTITY` at 4,096 bytes); round 2's `GIT_OUTPUT_MAXIMUM` of 4 MiB is what lets it say so.

**The heads these runs were made at.** The matrix, the counts by environment and the replacement rehearsal (A, B, G1 to G4, K and its control) ran on a clean clone of `fb86618`, the first refresh of the pin chain; the plugin's suites on the plugin's `c8213d3`; the six owned suites and the release check on `d33dc4a` (which differs from `fb86618` in one comment of `tests/test_local_resume.py`, a file the chain does not bind and whose 38 tests ran in the matrix) and again on `0e65dcf`, which has this section in it. At `0e65dcf` the whole matrix ran once more as well, in the same *real* environment: 33 runs, 9.2 minutes, every exit status 0, `git status` clean after each, and every count equal to the table above (the load average was 7.6 to 14.1); the six owned suites there gave 46 OK, 76 with the one failure on purpose, 45 OK, 66 OK, 21 OK and 23 OK, at a load average of 7.0 to 9.0, and the controller's release hold had the same text byte for byte. What follows `0e65dcf` is this paragraph and the refresh of the chain after it, which change `docs/TESTING.md` and the four files that the refresh rebuilds (the freeze, its archive, the handoff and the CI lock) and no other file, and the owned suites and the release check were run a last time on the head that ends the series, with the same results.

**Not run.** A real agy (any version), a real tmux session, the 0.23.0 test bed, an Omnigent server of the owner, the page, so K1 (the page's model pick within one deadline) is still shown with fakes and the real package only; macOS and its jobs (K2's `ps` path, the Mac side of the replacement, `UV_LINK_MODE=clone`), Windows and WSL2; whether a 0.16.0 host continues a conversation that a 0.23.0 host wrote; the 10 retention cases of the plugin's UI installer (AppArmor refuses the private PID namespace they need, and the Docker job of the plugin's CI was not run); the plugin's `native-ui` job (Pi Web at its pinned commit with `npm ci`, `tsc` and `next build`) and its `npm audit`; the shared-runtime and Pi Web SDK steps of `deployment-ci.yml` (they need `npm ci` and the network) and the workflows themselves (no GitHub run exists); the genuine Ubuntu acceptance (it runs on the pull request, not for a tag); bash 3.2 (none here); `tests/macos-installer.mjs`; the second server of the plugin's contract job (0.26.0); K at other moments than 1.0 s after the set-aside, and with a parent other than a plain process that does not collect (a real Pi Web as the parent); the G and K scenarios in CI (they are scratch only).

**Open.** (1) K, G1 to G4 and their helper are not in the repository: the next integration has to write them again, or the repository's rehearsal gets them. (2) K2 is the plugin's own change and no person has read it; it was run here with a zombie made by a helper, with the real uv and the real PyPI, but not under a real Pi Web that fails to collect a child. (3) `tests/replace-uv.test.mjs` fails in an environment where uv finds Python 3.12 in a folder that also has an `omnigent` (the SDK's venv); that is the test's environment and not the plugin's code, but the plugin's own CI puts the SDK's `bin` on `PATH`, so it may meet it there (not checked). (4) The owned suites give short budgets to the processes they start; on a loaded machine one or two of their tests can fail for want of time, and a repeat decides (the runs here did not need one). (5) `test_the_review_page_is_about_the_release_that_version_names` and the release hold above stay until the AI reviews of 0.2.19 are recorded on `docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` and the chain is frozen again with them. (6) Every line of this section, like the code it tests, was written and run by AI agents; no person has reviewed any of it.

## Release and documents, round 3 of 0.2.19: the workflow's order, the release gate, the install root, the Mac route, the way back, the wording about time — 2026-12-18 (Linux x86_64, bash 5.2.21 and a Linux-built GNU bash 3.2.0, Python 3.12.3, Node 22.23.4; load average about 8 and 415 GB free on the disk)

Written and run by an AI agent (a fixer of the workflow); no person has read the code, the documents or these results. Everything ran under `env -i`, with `HOME` and `TMPDIR` in a scratch directory, no `PI_AGENT_*` variable and a `PATH` without the live installation, `umask 022`, one suite at a time, in a copy of the work tree made under `umask 022`; `PA_TEST_NODE` was a copy of the Node 22.23.4 binary. The live Pi Agent installation, its host, Pi Web and every server were neither started, stopped, written to nor tested against, and no process of a suite was left behind.

| change | what it is | where it is checked |
|---|---|---|
| `.github/workflows/deployment-ci.yml` | the authority suite is the last step of the job `recovery-and-plugin` and still has no condition; the four steps after the native acceptance (custody, reaper, shared runtime, composite) run unless the run was cancelled (`if: ${{ !cancelled() }}`), so one failure does not hide the others; the header comment of the rehearsal job names no finding and no source commit | `tests/test_owned_ci_authority.py::WorkflowTests` and `tests/test_owned_native_acceptance.py::WorkflowTests` (1 test, OK); the file parsed with PyYAML, 16 steps in the order described |
| `scripts/owned-ubuntu-acceptance-ci.py`, `release COMMIT` | an owner's acceptance sentence that names another release as well as this one is `REVIEW_PAGE_NOT_FOR_THIS_VERSION`; Git's output is read up to 4 MiB plus one byte and then reading stops (`GIT_OUTPUT_TOO_LARGE`), and a Git command that takes longer than 10 seconds is ended | `tests/test_owned_ci_authority.py`: 2 new tests (the bytes read on the pipe are the bound plus one, and no Git process is left; a hanging Git is ended at the time it is given, 0.5 s and 1.5 s tried) and the extended review-page tests (7 more cases, the three pinned `GIT_OUTPUT_TOO_LARGE` sentences changed); 78 tests in all (76 before) |
| `install.sh`, `lib/common.sh` | an install root, or `PI_AGENT_DATA_DIR`, with a blank (space, tab, line break) is refused first of all, for every list of stages, with the variable named and nothing changed (`pa_check_install_root`); a path of more than 74 characters is not checked; on a Mac the end-of-install report adds the line that the host has to be stopped by hand first | `tests/disk-preflight.sh` section K (28 checks), `tests/omnigent-upgrade-report.sh` (6 more checks) |
| `tests/omnigent-pin-consistency.sh` | the five numbers that `lib/common.sh` copies from the plugin's source are compared with it: the plugin's 1 GiB floor, its estimate of a new environment, the order of the two environment sizes, the line of its disk rule, and the uv release of `lib/pins.sh` against the plugin's own | the suite: 12 checks (7 before); each of four changed numbers (`PA_PLUGIN_FLOOR_MIB` 1024 to 512, `PA_PLUGIN_NEW_ENV_MIB` 600 to 700, `PA_PLUGIN_ENV_MIB` 580 to 650, `PIN_UV_VERSION` to 0.12.11), made in a copy, failed exactly one new check; the check of the disk rule's line was not mutated, because the plugin archive is pinned by its hash |
| `README.md`, `docs/RELEASE-PREPARATION.md`, `docs/OPERATIONS-GOTCHAS.md` (sections 27 and 28), `docs/ANTIGRAVITY.md`, `docs/MACOS-CUTOVER.md`, `docs/TESTING.md`, `candidate-packages/manifest.json` | what depends on the day it was written is written as a procedure (when a release counts as accepted, how a failed owned suite is run again, what the review page has to say), no finding ids, no statement about a particular server, no statement that the plugin build is unpushed; the way back to 0.2.18 as two routes for Linux and the additions for a Mac; the Mac route of the upgrade (the host stopped by hand first); the plugin's row of the manifest names no state of its branch | read; `tests/artifact-manifest.test.mjs` (26 OK); `grep` for the removed phrases finds only the address that 0.2.18 already named in section 14 of `docs/OPERATIONS-GOTCHAS.md` (a command for a person to run) and in `docs/MACOS.md` |

When this section was written, every sentence of those documents and of `install.sh` that depends on what the plugin of the final build does (the copy that it keeps after a replacement, `pi-omnigent repair --rollback`, its stop and its search for processes on a Mac) carried the words "(plugin 0.3.45-antigravity.0)", so that it could be checked against that plugin's own source before the release. **That check was made in the integration of round 3 (the next sections) against the plugin's source commit `d23a1eb`, and the marks are gone** (`grep -n '(plugin 0.3.45-antigravity.0)' README.md docs/*.md install.sh` finds nothing); several of the sentences were wrong for that build and were rewritten (the next section says which), and `install.sh`'s sentence for a Mac no longer prints the plugin version.

Counts (all in a clean copy of the tree, under `umask 022`):

| suite | result |
|---|---|
| `tests/disk-preflight.sh` | 118 passed, 0 failed (90 before); the same under a Linux-built GNU bash 3.2.0 |
| `tests/omnigent-pin-consistency.sh` | 12 passed, 0 failed (7 before) |
| `tests/omnigent-upgrade-report.sh` | 44 passed, 0 failed (38 before); the same with `install.sh` sourced by bash 3.2.0 |
| `tests/omnigent-fresh-install.sh` · `tests/installer-rerun.sh` | 16 passed · 30 passed and 1 SKIP line (no uv 0.12.10 on the `PATH` of the run) |
| `node --test tests/artifact-manifest.test.mjs` · `node --test tests/pi-agent-doctor.test.mjs` | 26 pass · 32 pass |
| `install.sh` under bash 3.2.0, with a blank in `PI_AGENT_HOME`, with no stage and with a stage that does not exist | refused with the message, exit status 1, nothing created in that folder |

**The owned-acceptance pin chain was not refreshed by these commits.** They change bound files: `install.sh`, `lib/common.sh` and `candidate-packages/manifest.json` (rows of the installer lock), and `.github/workflows/deployment-ci.yml`, `docs/TESTING.md`, the controller and `tests/test_owned_ci_authority.py` (rows of the freeze). In the tree as it is, `tests/test_owned_ci_authority.py` ran 78 tests with 42 failures and 21 errors, almost all of them `IMMUTABLE_SOURCE_DRIFT` (the bound bytes are not the locked ones), and the other five owned suites are expected to fail the same way. The chain is refreshed once, after the last change to any bound file. To show that nothing but that is wrong, a scratch copy of the tree (a new Git repository in a scratch directory, never the work tree) was refreshed with the tools that recomputed the chain for 0.2.18 and for the assembled 0.2.19 (`members.py`, `regen.py installer --write`, the constants `INSTALLER` and `SOURCE_LOCK_SHA`, `regen.py chain --write`, then check mode, which found the rebuilt documents equal to the written ones): the installer lock kept its 51 rows (3 changed), the freeze its 36 rows (5 changed), the plugin inventory its 45 members (none changed). Over that copy, one run of each, at a load average of 7.6 to 8.3: `tests/test_owned_native_acceptance.py` 46 tests OK (16 s); `tests/test_owned_ci_authority.py` 78 tests, 77 OK and **1 failing on purpose** (`test_the_review_page_is_about_the_release_that_version_names`, 43 s); `test_owned_process_custody.py` 45 OK (25 s); `test_owned_custody_*.py` 66 OK (25 s); `test_owned_proc_lifecycle.py` 21 OK (3 s); `tests/test_owned_suite_reaper.py` 23 OK (51 s). On the next commit (wording of marks in three documents that no owned suite reads), with the chain refreshed again in a scratch copy in the same way (the same rows changed): `tests/test_owned_ci_authority.py` 78 tests, 77 OK and the 1 on purpose (47 s); `tests/test_owned_native_acceptance.py` was run 5 times: 46 OK at a table of 0.18 MB and 46 OK at 0.93 MB (made with 4,500 loopback connections), and 4 of its tests failed with `CUSTODY_READ_BOUND` in the 3 runs at 1.17 to 1.19 MB (two of them with the table as other runs had left it, one with 6,000 connections made on purpose), as the re-run policy above says. These are all the runs of that suite on that commit: none is left out.

**Not run.** A real Mac (the bash 3.2 here is a Linux build; the Mac route of the upgrade and of the way back is reasoned from the plugin's source and from sections 5, 6 and 21 of `docs/OPERATIONS-GOTCHAS.md`, not run); GitHub (no run of any workflow exists, so the order of the steps and the time limits are shown by parsing the file and by the two workflow tests only); `tests/upgrade-rehearsal.sh` and the replacement itself (the plugin's source is being changed by its own fixer, and these commits do not touch what the rehearsal tests); the kept copy of the old Omnigent and `pi-omnigent repair --rollback` (they belong to the plugin's final build); the scenarios G1 to G4 and K of the integration, which are still not in the repository; the macOS jobs; the genuine Ubuntu acceptance.

**Open.** (1) The pin chain has to be refreshed after the last change to a bound file, and the review page written (`docs/OWNED-DRAFT-AUTHORITY-REVIEW.md` still has to be about 0.2.19: it has to say that `install.sh` refuses a root with a blank, and which counts of bound files it names). (2) A path of more than 74 characters is still not checked by the installer. (3) The refusal of a blank blocks the whole installation, also its parts that do not need Omnigent. (4) The sentences marked "(plugin 0.3.45-antigravity.0)" had to be checked against the plugin's final build: done in the integration of round 3, below. (5) `tests/artifact-manifest.test.mjs` still names the source commit of the plugin build as a constant (lines 89 and 130), which has to move with the manifest's `sourceCommit` (it did, at that integration; it is still a constant that the next plugin build has to change by hand).
