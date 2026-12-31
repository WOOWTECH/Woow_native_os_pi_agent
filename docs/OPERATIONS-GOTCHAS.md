# Operational gotchas on a Mac

Written 2026-11-02 while the installer was being built, for whoever works on
the signing/notarization track next. These are measurement and process traps,
not code bugs — every one of them cost real time here. `docs/MACOS.md` covers
the code-level findings (keychain path, flock); this file covers the rest.

## 1. Any keychain or certificate check over SSH is a FALSE NEGATIVE

A plain `ssh` session cannot reach the login Keychain:

```
security show-keychain-info  →  User interaction is not allowed.   (exit 36)
security find-identity -v    →  (prints nothing, or misses identities)
claude auth status           →  loggedIn: false   ← even when it IS logged in
```

This produced a wrong conclusion here twice. A user's own `claude`, with that
user's own HOME, reports `loggedIn: false` over SSH while their Omnigent is
demonstrably working.

**Always measure in the GUI session:**

```bash
echo "$PASS" | sudo -S -p '' launchctl asuser "$(id -u)" sudo -n -u "$(whoami)" <command>
```

Same applies to `security find-identity`, `notarytool`, `productsign`, and
anything that touches the keychain. A cert that "isn't there" over SSH may be.

## 2. The sudo timestamp expires mid-operation

The pattern above primes a sudo timestamp, then relies on `sudo -n` inside. The
timestamp expires in ~5 minutes. During a long step (a 136 MB download took 6.5
minutes here) the inner `sudo -n` then fails with `a password is required`, and
whatever came after it silently does not run.

That cost a bogus `16 passed, 8 failed` smoke result: `launchctl bootout` had
run, the matching `bootstrap` had not, so pi-web simply was not up. Nothing was
actually broken.

**Re-prime sudo immediately before each privileged call**, or run the whole
sequence inside one `launchctl asuser ... bash -c '...'`.

## 3. `</dev/null` kills the password you piped into sudo

```bash
g(){ echo "$PASS" | sudo -S -p '' launchctl asuser ... "$@" </dev/null; }   # BROKEN
```

The redirect applies to the whole pipeline and replaces the piped password:
`sudo: no password was provided`. Prime sudo separately instead.

## 4. After sourcing `pi-agent-env.sh`, `~` is the SCOPED home

`pi-agent-env.sh` sets `HOME=$PI_AGENT_HOME/home`. Any later `~/...` in that
same shell resolves there, not to `/Users/<user>`.

This went wrong when someone was asked to run two commands: the first sourced
the env, the second used `~`, and the symlink landed at
`…/pi-agent/home/.local/share/pi-agent/home/Library/Keychains` — a nested path
that does nothing.

**Use absolute paths in anything handed to someone else to run**, and note that
`$SCOPED/home/.local/bin/` holds the real `pi-web` / `pi-omnigent-web` Omnigent
launcher shims — do not `rm -rf` that `.local` while cleaning up a mistake.

## 5. The Omnigent host caches engine readiness — restarting pi-web is NOT enough

After fixing anything an engine depends on (credentials, gateway, keychain), the
plugin keeps reporting the old state. `launchctl kickstart` on pi-web does not
clear it: the running host is reused.

```bash
HOME="$A/home" OMNIGENT_CONFIG_HOME="$A/home/.omnigent" \
  "$A/data/omnigent-plugin/uv/tools/omnigent/bin/omnigent" host stop
# then restart pi-web; it relaunches the host through the shim
```

Only after that did `claude` go from `needs-auth` to `ready=True` with models.

## 6. `managerRunning=false` is cosmetic on macOS, and the plugin cannot see its host there

The plugin confirms its host process by reading `/proc/<pid>`, which macOS does
not have, so it always fails to confirm. The host is fine and the engines work.
Linux shows the same `false` with everything verified. Do not chase it.

Two things follow from that blindness on every pi-web restart:

- **The plugin tries to start another host.** It cannot see the running one, so
  `ensure_host()` spawns `omnigent host`, omnigent refuses the duplicate and that
  process exits: `Error: A host daemon is already running for this server` in
  `data/omnigent-plugin/host.log`. Harmless, and it is what brings a host back
  when one really did die.
- **`HOST_PROCESS_MISSING` was a false alarm.** `resume()` then checked for the
  process it had just failed to see and reported the connected host as gone:
  phase `error`, the same pid still running, until `pi-omnigent repair` adopted it.
  The darwin patch now applies that check only where `/proc` exists, so on a Mac
  the server's answer decides; a host that never comes back still ends in
  `HOST_CONNECT_TIMEOUT`. On an install from before that edit, `repair` still clears
  it. No process identity is emulated, and `disconnect`'s check before a signal is
  unchanged (docs/MACOS.md, "If the daemon paths are needed later").

## 7. Port 30141 answering 200 does not prove the LOCAL pi-web answered

An SSH tunnel left open from another machine can hold that port, so `/`,
`/api/home` and `/omnigent` all return 200 while the Mac's own pi-web is in an
`EADDRINUSE` restart loop. Confirm the responder:

```bash
curl -s localhost:30141/api/home | python3 -c 'import sys,json;print(json.load(sys.stdin).get("home"))'
```

It must print this machine's scoped home.

## 8. Do not restart or stop an existing Omnigent installation's daemon

The daemon that runs from `~/.omnigent` (the `ai.omnigent.host` job on a Mac) belongs to
an Omnigent installation that was already on the machine, with running sessions of its
own. It is separate from this install's host. Stopping the scoped host (§5) does not
touch it — note its pid first, and check that it survived afterwards:

```bash
ps -p <pid of that daemon> -o pid=
```

## 9. `tr` does not understand `\xNN`

`tr -d "\"\x27\n"` silently deletes the characters `x`, `2`, `7` as well. Used
on an API key, it produced a corrupted key and a confusing `401` that looked
like a credentials problem. Extract with `sed -n 's/^KEY=//p' | head -1`.

## 10. The auto-mode classifier blocks some legitimate steps

Reading a k8s secret, creating a link inside `~/Library/Keychains`, and even
printing the *lengths* of lines in a credential file were all refused here. If
you hit this, hand the exact command to a person to run rather than working around it.

## 11. A signing identity can exist only as a `.p12` — not in any keychain

Even measured correctly in the GUI session, `security find-identity -v` can list
only `Apple Development` and `Apple Distribution` identities. That does **not**
mean the team has no Developer ID. A signing identity (the *Developer ID
Application* certificate, for one) may exist only as a `.p12` outside every
keychain: electron-builder, for example, imports a `.p12` named by `CSC_LINK` into
a throwaway keychain at build time, so the identity never has to be in the login
keychain.

Reading `find-identity` as "no certificate" led to a wrong correction here and a
false request that someone go and create one. The signing material is kept outside
this repository, so do not conclude from the keychains alone that a certificate is
missing.

Also from that track: `codesign` does not find an identity that lives only in a
temporary keychain unless that keychain is on the user search list
(`security list-keychains -d user -s <kc> <existing list>`), even with
`--keychain`. Restore the original list in a `trap`.

## 12. In a scoped-HOME session, the search-list fix silently does nothing

Sessions that run inside this install (anything launched by its Omnigent host)
have `HOME=$PI_AGENT_HOME/home`. There, `security list-keychains -d user`
reads and writes the **scoped** home's preferences — it even shows a different
list from the real one (here: only `login.keychain-db`, without the
`electron-builder-root-certs.keychain` the real list has). And `codesign` run
under that HOME does not find the signing keychain's identity **whichever list
was edited** — while `find-identity` on that keychain lists it as valid.
Measured on a test Mac:

| search list edited in | `codesign` ran with | result |
|---|---|---|
| scoped home | scoped `HOME` | `no identity found` |
| real home | scoped `HOME` | `no identity found` |
| real home | real `HOME` | signs |

An earlier version of this section said `codesign` "searches the real user's
list". The second row disproves that: what matters is that `codesign` itself
runs with the real home. `scripts/build-macos-pkg.sh` handles this on its own
(`as_real_home` wraps `security`, `codesign` and `productsign`), so it can be
run from a scoped session. By hand, run the whole signing sequence with the real
home:

```bash
env HOME=/Users/<user> bash -c '
  orig=$(security list-keychains -d user | tr -d "\"" | xargs)
  trap "security list-keychains -d user -s $orig" EXIT
  security list-keychains -d user -s "$KC" $orig
  codesign --force --options runtime --timestamp --keychain "$KC" --sign "$IDENT" "$BIN"
'
```

A related trap in testing this: a script that pipes `codesign` into `sed`
without `pipefail` reports success when signing failed, and a following
`codesign --verify` on a copied system binary then "passes" against **Apple's
original signature**. Check `Authority=` in `codesign -dv`, not just that
verification passed.

## 13. Two Omnigent hosts with one name take each other's registration away

Sections 13–16 were added with v0.2.2, after the host-name incident on a test Mac
(2026-11-02/03): this install's scoped host and the Mac's existing Omnigent host were
both named `Example-MacBook-Air.local`, under one account. `docs/MACOS.md` used to
call that cosmetic ("a second host with the same display name … nothing
functional depends on it"). **That was wrong.**

The server (`omnigent` 0.16.0, `host_store.upsert_on_connect`, read in the package
this installer pins) finds a connecting host by `host_id` and, failing that, by
the (workspace, user, **name**) triple. A new `host_id` arriving under a taken
name is treated as the same machine coming back with a new identity, and
`_rotate_host_id` runs: the conversations bound to the old row get `host_id =
NULL`, the old row is **deleted**, a new one is inserted (it keeps the old
`created_at`), and the conversations are bound to the new row. Two live daemons
with one name therefore do this to each other on every tunnel reconnect. What it
looks like:

- one entry in the host picker flipping between online and offline;
- `GET /v1/hosts/<id>` answering 404 for an id that was valid a minute ago (§14
  is what that does to a restart);
- conversations that open on the *other* daemon (§15).

What v0.2.2 does about it:

| | |
|---|---|
| unique by construction | `wire` writes `host: {name: "<hostname> (pi-agent)"}` into this install's own `home/.omnigent/config.yaml` when it has no name. omnigent keeps a name it finds and generates only the `host_id`. |
| refused when taken | a plugin patch checks `GET /v1/hosts` just before the plugin starts a host. Any other host of the account with the same name — online **or offline**, an offline duplicate still owns bound conversations — and nothing is started: `HOST_NAME_COLLISION`, whose message names the other host and gives the exact line to proceed. |
| fail closed | if the server cannot be asked (unreachable, 401/403/5xx, not the expected JSON) nothing is started either: `HOST_NAME_UNVERIFIABLE`. Connect and resume already need the server one call earlier, so this blocks nothing that could have worked, and failing open would let a flaky link trigger the one thing that cannot be undone. There is no generic bypass variable. |
| intentional takeover | `PI_AGENT_TAKEOVER_HOST_ID=<first 8+ hex characters of the host being replaced>`; every colliding host's id must start with it, and that host must be offline. `1`, `true` or a typo do not work. |
| tooling | `pi-agent-host-name check` / `set NAME` / `seed`. |

**Where a person sees a refusal** (measured through the plugin's own Node layer by
`tests/host-name.test.mjs` D2, not assumed):
the plugin stores it in `data/omnigent-plugin/state.json` as `{code, message}`.
`pi-omnigent connect` prints **only the code** — the plugin prints codes only, by
design. `pi-omnigent status` and `repair` print the whole message, as JSON. Settings →
Omnigent shows the localized *hint* the plugin keeps per code, not the message, so
the patch adds hints for the three new codes (without them Settings would say only
"something needs attention"). All of them lead to `pi-agent-host-name check`, which
prints the last refusal as written — real newlines, the other host's id, the exact
commands — and exits 1 while one is pending.

An install that already has a name — including one equal to the plain hostname —
is **not** renamed (it may be registered and in use): `wire` prints a warning and
`pi-agent-host-name check` says so. To fix it: `pi-agent-host-name set "<hostname>
(pi-agent)"`, then `pi-agent restart` — a running host keeps the name it started
with.

The seeded name is unique against hosts that are *not* pi-agent installs. Two
pi-agent installs on one machine (a second one on another `PI_WEB_PORT`) would
seed the same `<hostname> (pi-agent)`; the second to connect is refused by the
guard and told to `set` a name of its own.

Limits, stated plainly: the guard covers hosts *the plugin starts*, at the moment
it is about to start one. It does not stop someone running `omnigent host` by
hand, or an Omnigent app, under a taken name — the seeded default is what keeps
the common case apart. And nothing in the rotation moves conversations *back*, so
after a collision check which host each conversation is bound to.

The two ways to run a second host — side by side, or replacing one on purpose —
are laid out in `docs/MACOS.md` ("Host names must differ") and, for the
replacement, `docs/SESSION-HOME.md`.

## 14. A deleted registration deadlocks the restart — recover with `repair`, under `env -i`

Once the `host_id` in this install's config has no registration row — rotated out
by §13, deleted in the UI, or replaced by `omnigent host reset-id`, which mints an
id nothing has registered yet — restarting pi-web does not bring the host back.
The plugin's `resume()` asks `GET /v1/hosts/<host_id>` **before** it calls
`ensure_host()`; the answer is 404 (`HTTP_404`), `resume()` raises, and the host
is never started — so it can never register again. The restart reports the error
every time and heals nothing.

`connect()` has no such pre-check, and reuses the stored login when it is given no
credentials. The plugin CLI's `repair` goes through it when `state.json` has
`loginConfirmed: true` for the same server:

```bash
env -i "$HOME/.local/share/pi-agent/bin/pi-omnigent" repair --server <server>
```

(your `PI_AGENT_HOME` instead of the default path if you moved it). If it answers
`FRESH_LOGIN_REQUIRED`, there is no confirmed login to reuse: use `connect --server
… --username … --password-stdin`.

Why `env -i`: `ensure_host()` scrubs only six variables from the environment of the
host it spawns (`OMNIGENT_HOST_ID`, `OMNIGENT_HOST_NAME`, `RUNNER_SERVER_URL`,
`RUNNER_AUTH_TOKEN`, `OMNIGENT_RUNNER_AUTH_TOKEN`, `OMNIGENT_HOST_BINDING_TOKEN`).
Typed in a shell that belongs to an Omnigent session — a conversation's terminal,
a coding agent's shell — the rest (`OMNIGENT_RUNNER_*` and friends) come along
into a daemon that is supposed to be this install's own. `env -i` clears them; the
wrapper re-establishes `PATH`, `HOME` and the install's variables itself, which is
why the command uses the absolute path. To take over a host on purpose, add the
variable after `-i`: `env -i PI_AGENT_TAKEOVER_HOST_ID=0a1b2c3d …/pi-omnigent
repair …`.

## 15. A conversation follows its host binding — and the daemon behind it may have another HOME

A conversation is bound to a `host_id`; whichever daemon currently holds that
registration serves it. After a rotation (§13) or a takeover, that can be a daemon
with a different `HOME`, working directory, MCP servers and plugins than the one
the conversation started on — here, the scoped install (`HOME=$PI_AGENT_HOME/home`)
versus a host that runs with the user's real home.

Measured on a test Mac: the work on this track ran in a conversation served by the
Mac's existing live daemon — the real `HOME` — while its working directory was the scoped
home. `~` is the real home there, until a script sources `pi-agent-env.sh`, after
which it is the scoped one (§4); a relative path means the scoped home either way.
Use **absolute paths** in anything run from such a conversation, and check which
daemon serves it before trusting `~` or the working directory. Never run
`omnigent`, `pi-omnigent connect` or `repair` from there without knowing whose
config it will resolve.

## 16. Read the RESULT line of a script's result file, not whether the script finished

The host-rename script on a test Mac ran to the end and exited 0 — and its result
file ended `RESULT: UNVERIFIED`. The rename had gone through but the check that
proves it could not run, because of §14. "Finished" told nothing; the last line
did, and reading only the first would have reported success.

For any script whose job is to change something and prove it: make the last line of
its result file exactly one of `RESULT: OK`, `RESULT: FAILED <why>` or `RESULT:
UNVERIFIED <why>`; read *that* line (`grep '^RESULT' file | tail -1`), not the exit
status, the presence of the file or the word "done"; and treat a missing RESULT
line as a failure, not as a pass.

## 17. A child inherits its parent's umask — a strict script made a whole host strict

`pi-agent-session-home-macos` keeps `umask 077` for its own files (backups, tokens, the
journal). In v0.2.3 the cutover started the new Omnigent host through the plugin's
`pi-omnigent repair`, a child of that worker. `env -i` clears the environment; it does
not touch the umask. The host lives on and every session under it — runner, tmux,
`claude`, `codex`, `pi` and their shells — inherited 077.

**Measured on the first Mac cut over** (2026-11-03): a shell inside a conversation said
`umask 077`; a git worktree made there came out with every file 600/700 (52 of 52); a
`.pkg` built there was unreadable by the user it was installed for (§18). The replaced
launchd job had run with launchd's default 022 — neither parked plist carries a `Umask`
key — so nothing about the Mac had said "private" before the cutover.

**Measure a host's umask for real, without reading its memory:** the server can ask a
host to create a directory (`POST /v1/hosts/<id>/directories`, body `{"path": "<abs>"}`,
bearer token of the host's owner, a browser User-Agent for Cloudflare). The *host
process* runs `os.makedirs(path)`, so the directory's mode is `0777 & ~umask` of the
host: **700 → umask 077; 755 → umask 022.** Read it with `stat -f %Lp` and remove it.
On this project's two Macs: the cut-over host 700, the one restarted afterwards by
pi-web 755.

Already cut over with v0.2.3? `pi-agent-session-home restart` (pi-web, started by
launchd, starts the host with the normal umask), then measure again. Files made in the
meantime keep their modes; `find <dir> -newer <state file> ! -perm -o+r` lists them.
From v0.2.4 the repair runs under the replaced job's umask (its plist's `Umask`, else
022) and the dry run's plan says which.

The general rule: anything that starts a long-lived process from a script that tightened
its umask must put the umask back for that process, and say so in a test that reads the
*child's* umask — a fake host that records its own is enough.

## 18. A pkg built under a strict umask installs, then cannot run

`tar xf -` and `mkdir` apply the builder's umask. Built from a shell with umask 077
(§17), v0.2.3's payload was root-owned `install.sh` mode 700. The postinstall hands the
work to the console user (`launchctl asuser … sudo -u`), who got

```
/bin/bash: /usr/local/lib/woow-pi-agent/install.sh: Permission denied      (exit 126)
```

in `/var/log/woow-pi-agent-install.log` while `installer` itself printed only "The
upgrade failed" in the system language — the second line, not the first, says why. The
user-level install was untouched (the failure came before `install.sh` ran). It was found
by installing the pkg on a second Mac *before* publishing it; the pkg was discarded.

`scripts/build-macos-pkg.sh` no longer depends on who runs it: `umask 022`, an explicit
`chmod -R u+rwX,go+rX` over the payload root (parents included), and a check after the
pkg is expanded that fails the build if any entry is unreadable by others or `install.sh`
is not executable by them (`tests/build-macos-pkg.sh`). Before publishing any pkg:
install it on a Mac that is not the build Mac.

## 19. Running the installer again over an install: `uv venv` needs `--clear`

"To update, install the pkg again" stopped at the omnigent stage on every machine that
already had an install:

```
error: A virtual environment already exists at `…/omnigent/venv`. Use the `--clear` flag
or set UV_VENV_CLEAR=1 to replace the existing virtual environment        (install.sh exit=2)
```

uv 0.12 (the pinned one) refuses to create a venv over a non-empty directory. The stages
before it — node, fetch, piweb, clis, paseo — had already replaced the plugin tree and the
pi-web tree, so the machine was left **half updated**: `wire` and `service`, which put the
scripts and the patches back, did not run. Visible effect on the Mac where it was found:
the session-home patch was missing from the freshly extracted plugin (it is applied when
pi-web starts), the running host and its 16 conversations were not touched.

Fixed with `uv venv --clear` (`tests/installer-rerun.sh`: the stage twice over one install
root, and over a half-made venv; plus a check against the real pinned uv). If you meet it
on an older install: finish the update by hand with `./install.sh wire service`, then
`pi-agent restart`.

A stage list that cannot stop in the middle is the real lesson: any stage that can fail on
a second run leaves the earlier stages' work in place. Re-running the whole installer over
a live install is a test every installer change owes (§19's test is the smallest form).

## 20. macOS asks per program — after a cutover the sessions run as a different program

macOS privacy ("TCC") consent for Desktop, Documents and Downloads belongs to the
*responsible program* of the process that touches the folder, not to the user. The
unified log names it:

```
log show --last 3m --info --debug --style compact \
  --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS "Handling access request"' | grep SystemPolicy
… kTCCServiceSystemPolicyDocumentsFolder | Sub:{<install>/node/bin/node}Resp:{identifier=node,
  responsible_path=<install>/node/bin/node, binary_path=/bin/ls}, ReqResult(Auth Right: Allowed (User Consent)…
```

For a Claude session of the Omnigent host that program is the install's own **`node`**
(`binary_path` is the tool the session ran). The replaced host was a different program
(uv's python), so consent given to it does not carry over; a native `codex` binary would
be a third (not tested).

**Measured 2026-11-03:** on the first Mac — Documents, Downloads, Desktop already *Allowed (User
Consent)* for the install's `node` (the install had been used there before the cutover),
`AllFiles` *Denied (Service Policy)*, i.e. no Full Disk Access, which is normal. On the
second Mac — all three **not decided**: the first session that goes into one of those
folders raises "“node” would like to access files in your Documents folder", on that
Mac's own screen; with nobody there the session waits. Its 16 conversations all start in
the home folder, so a prompt comes only when a session goes into Desktop, Documents or
Downloads.

**Check without raising a prompt:** run the private `TCCAccessPreflight` (CoreFoundation +
`/System/Library/PrivateFrameworks/TCC.framework`) from a process whose *responsible
program* is the install's node — a one-shot LaunchAgent whose `ProgramArguments` start
that node, which runs the install's python. 0 granted, 1 denied, 2 not decided. Calibrated
against the log on the first Mac (granted, granted, granted, denied: identical). A terminal is
the wrong place to run it: there the answer is for Terminal.

**Pre-answer once, at the Mac:** in any conversation on that host ask for
`ls ~/Desktop ~/Documents ~/Downloads` and click Allow; or add the install's `node` under
System Settings → Privacy & Security → Full Disk Access (broader than needed). Nothing here
can be pre-granted from a script: the TCC database is protected by TCC itself (`sqlite3`:
"authorization denied" even for the account's own file).

## 21. Pi shows no models in Omnigent: the host started before the patch was on disk

`omnigent-model-options-patch.py` makes Omnigent's Pi picker list the models of the gateways Pi was
given in `models.json` (LiteLLM, Ollama, vLLM). What it does depends on the omnigent release. It knows
two; each has the SHA-256 of the file it applies to and of the file it must produce, and any other file
or release is left alone with the reason in the log (`SKIPPING`, or both hashes):

- **0.16.0.** Upstream reads only `auth.json` INTERSECT `models-store.json`, so a gateway declared in
  `models.json` is invisible (`MODELS_UNAVAILABLE`; `pi: ready=false, 0 models` in `pi-omnigent catalog`).
  The patch sends the empty case to `pi --list-models`. This is the build the fleet has run since 0.2.x, byte for byte; it stays because
  hosts that have not moved to 0.23.0 still run it. A file an earlier edition of the script patched is
  converged to the same result.
- **0.23.0.** Upstream lists the logged-in providers and every `models.json` provider that has an
  `apiKey` (the LiteLLM block `pi-agent-litellm` writes has one) by itself, and applies `enabledModels`.
  The 0.16.0 replacement is **not** applied (it would also fail: 0.23.0 renamed `_global_pi_agent_dir`).
  What upstream still skips is a provider declared with no `apiKey` and no login. For exactly those the
  patch asks `pi --list-models` and adds the models the provider declares that Pi reports; nothing else
  changes, and nothing is started when no such provider is declared. The CLI gets 9 s here (12 s on
  0.16.0): the host route gives up at 15 s and upstream's `enabledModels` curation, up to 3 s, runs after
  the ask. **Pi decides what is available**:
  Pi 1.4.0 lists nothing of a provider it cannot authenticate, and cannot start it either (`No API key
  found for <provider>`; checked offline, 2026-12-17). So for a local gateway declared without an
  `apiKey` the patch adds nothing, on purpose, and the picker does not offer a model that cannot start:
  give it the dummy key Pi's own documentation uses for Ollama (`"apiKey": "ollama"`) and upstream lists
  it. Rows do appear when Pi serves the provider another way, e.g. a built-in provider whose `baseUrl`
  `models.json` overrides and whose key is in the environment. A built-in provider authenticated only by
  an environment variable and **not** declared in `models.json` is not listed on 0.23.0; the 0.16.0
  fallback did list it. A model the picker adds is not known to `pi_own_login_serves_reference()`, which
  is upstream's and only matters next to an omnigent-managed default provider.
- Any other release (0.24.0, 0.26.0, ...) is skipped until it is read, run and added to the table in the
  script, with its fixture and tests (`tests/test_omnigent_model_options_patch.py`).

It has to be on disk **before the host starts**: the host loads the module once and keeps it for its
whole life, and **restarting pi-web does not restart the host** (the same pid before and after a
`launchctl kickstart -k` of the service, measured on an Intel Mac).

`pi-web-start.sh` applies it at every service start, to the omnigent the plugin installed
under `data/omnigent-plugin/uv/tools/omnigent` -- and skips the step when that does not exist
yet. On a fresh install it does not: the plugin installs omnigent 10 to 76 s after the
service starts (measured on two Intel Macs; from its boot, or from `pi-omnigent connect`). The first host then started from
an unpatched module: `pi-omnigent catalog` showed `pi: ready=false, 0 models` next to
`claude 4 / codex 3`, while `pi --list-models` listed all 85 and `pi auth check` said `ready`.
Nothing in Omnigent says why. The same happened whenever the plugin reinstalled omnigent
(`uv tool install --force` builds a new venv, and the patch went with the old one).

`omnigent-plugin-model-options-hook-patch.mjs` (applied by `fetch`, `wire` and every start,
like the host-name guard) makes the plugin run the patch itself right after its
own `uv tool install`, with the tool's interpreter, before it looks at the result -- so no
host can have started from that omnigent yet, and it does not matter which process installs
it. Inert when `PI_AGENT_HOME` is unset (the container images) and it never fails the install.
Since 0.2.18 it runs the patch of section 24 in the same place. Since 0.2.19 it makes the plugin run one step,
`omnigent-apply-patches.py`, which applies every Omnigent patch of the kit in a fixed order, and so does
`pi-web-start.sh`: [OMNIGENT-PATCHES.md](OMNIGENT-PATCHES.md) has the list, the contract of a patch and how to add one.

**Measured on one Intel Mac, same machine, before and after** (`list-models` matches in the
omnigent the plugin had just installed; 0 is unpatched, 4 patched): `pi-omnigent
install-dependencies` with nothing else started, 0 and 4; a real first service start, 0 and 4.
The start script's own step had not run in either: nothing to patch yet at that point.

**On a very busy Mac the first boot may not install it at all.** Seen once, at a load average
near 50 on 4 cores: `data/omnigent-plugin/boot.json` said `"phase": "error"`, "Omnigent
initialization needs attention in Settings", the plugin's `uv/` did not exist 6 minutes later,
and nothing retries. The same install at load 7 had omnigent within 76 s. `boot()` swallows the
exception, so the failing step was not captured; `locked()`'s 5 s limit for its helper is the
suspect, not proven (the helper took 0.1 to 0.6 s at load 7). It does not leave Pi unpatched:
`pi-omnigent connect`, or connecting in Settings -> Omnigent, installs omnigent too, and the
hook runs there as well.

**A host that is already running keeps what it loaded.** An install made before that patch, or
any host started before the patch landed, needs the host itself restarted once: stop the
`omnigent host` process (the plugin's `data/omnigent-plugin/bin/omnigent host …`, and its
`_zygote` child), then `pi-omnigent repair`. Check with `pi-omnigent catalog`: the `pi` entry
must list models.

**Check, with nothing running:** `grep -c list-models
data/omnigent-plugin/uv/tools/omnigent/lib/python3.*/site-packages/omnigent/harnesses/pi_native/credentials.py`
is 0 for an unpatched omnigent and 4 for a patched one (both releases). To see what the script would do
without writing anything: `data/omnigent-plugin/uv/tools/omnigent/bin/python bin/omnigent-model-options-patch.py
--tool-dir data/omnigent-plugin/uv/tools/omnigent --check`.

**A file that is neither the pristine nor the patched one** (a hand edit, or a release whose file differs)
is not touched: the log names the SHA-256 it has and the two it expected. To refresh it, check that
`credentials.py.orig` has the pristine hash, copy it over `credentials.py`, and run the script again. An
`.orig` left by another release (an in-place upgrade does not remove it) is replaced by the pristine file
of the release that is installed.

## 22. A Linux host stays offline after the upgrade to plugin 0.3.35: the managed omnigent is hard-linked

**Symptom.** After the pi-web restart that loads plugin 0.3.35, the Omnigent host never comes
back, and a reboot does not help. `data/omnigent-plugin/state.json` says `phase: error`,
`DEPENDENCIES_MISSING`, and Settings → Omnigent shows only "Omnigent maintenance preservation
could not be verified. Use the reviewed SDK source and retry." Nothing says why.

**Cause.** Plugin 0.3.34 and older installed omnigent (`uv tool install`) under
`data/omnigent-plugin/uv/tools/omnigent` with uv's default link mode. On Linux that is
`hardlink`: each file of the venv is a second name of a file in `data/omnigent-plugin/uv-cache`.
Plugin 0.3.35's maintenance preservation guard reads SDK files only when they have one link (a
patch of a shared inode would also rewrite the cache copy). It refuses with `unsafe-source-file`
and reports only the generic message. 0.3.35 itself installs with `UV_LINK_MODE=copy`, but only
when it installs or updates omnigent; it keeps an omnigent of the pinned version as it is.

Measured on an Ubuntu laptop installed on 2026-11-02 and upgraded on 2026-11-22: 6,892 files
with two links. A reproduction with uv 0.12.10 and omnigent 0.16.0 had 6,952 of 7,273, and the
0.3.35 guard refused with `unsafe-source-file`; after the repair below it reported `applied` and
then `verified`. CI never saw it: the plugin's CI and `owned-ubuntu-acceptance` both install
with copy mode. macOS is not affected (uv clones there: one link per file). Neither are the
container images: the plugin uses the image's `/usr/local/bin/omnigent` before its own copy.

**What `install.sh` does.** `fetch` runs `pi-agent-unshare-omnigent.py` before it unpacks the
new plugin. Each multi-linked file gets a byte-identical copy (same mode and timestamps) through
an atomic rename in its own directory, and the cache keeps its copy. 586 MB took 57 s, mostly
fsync. It changes nothing, and the install stops with the old plugin and Pi Web still in place,
in three cases:
- a shared file, or its directory, is not this user's or not writable;
- free space is less than the copies plus 64 MiB;
- free inodes are fewer than the copies plus 1,024, on file systems that count inodes.

A failure part-way, for example a disk quota or an I/O error, also stops the install before the
new plugin is unpacked. Each file is then either untouched or already an identical single-link
copy, and running the installer again finishes the job.

The helper prints one JSON line, and `reason` says why it stopped:
- `unsafe-tool-path`: a symlink in the tool path.
- `foreign-owner` or `foreign-owner-or-read-only`: ownership or permissions.
- `insufficient-space` or `insufficient-inodes`: not enough room for the copies.
- `changed-during-scan` or `changed-during-repair`: something wrote to the tree meanwhile; run it
  again.
- `repair-incomplete`, or `os-error` with an `errno`.

On an NFS home, a file the running host has open leaves a `.nfs…` name behind until the host
closes it. The helper ignores those names.

**Check:** `find "${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}/data/omnigent-plugin/uv/tools/omnigent" -type f -links +1 | wc -l`
is 0 when the guard can read the files. `pi-agent-unshare-omnigent.py <PI_AGENT_HOME> --check`
exits 3 when files are still shared.

**A host that is already offline** (upgraded by an installer without this step, so the helper
is not in `$PI_AGENT_HOME/bin` yet):
1. Run the fixed installer again from its source checkout (`./install.sh`): `fetch` repairs the
   files before it unpacks the plugin. To repair by hand instead, run
   `python3 -I -B <source checkout>/rootfs/bin/pi-agent-unshare-omnigent.py "${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}"`.
   A plain terminal does not set `PI_AGENT_HOME`; the default is `~/.local/share/pi-agent`.
2. From a terminal on that machine, restart pi-web: `systemctl --user restart pi-web.service`.
   Don't do this from a conversation running on that host: the host runs inside pi-web's cgroup,
   so the restart stops the host and every conversation on it until it reconnects.
3. Never run `omnigent host reset-id`. It makes a new host, and the old one and its
   conversations stay offline.

## 23. Pi Web serves a request that carries its build's preview-mode id without asking for the password: the id is replaced at every start

**Symptom.** None a user sees. With a password set, `GET /api/home` answers 401, but the same
request with the header `x-prerender-revalidate: <the preview-mode id of the published pi-web
tree>` is served: the password gate is skipped. With no password, the Host / Origin /
Fetch-Metadata checks are skipped the same way (`Host: untrusted.invalid` answers 403, and 200
with the header). Measured on 2026-12-07 on the v0.2.17 `piweb-0.10.0-linux-x64` asset (Pi Web
0.10.0, Next 16.4.6), started through the v0.2.17 `pi-web-start.sh`.

**Cause.** Next.js treats that header as an on-demand revalidation and skips all middleware for
it. In Pi Web the middleware is `proxy.ts`: the password gate and the Host / Origin checks. The
id is made when the tree is built, so every copy of a published tree carries the same one, in
plain text, in two places: `.next/server/preview-props.json` (Next 16.4 and later; the server
reads it once, when it is constructed) and `.next/prerender-manifest.json`, key `preview`
(Next 16.3). Pi Web 0.10.0 has no rotation code of its own: nothing in its sources names either
file. The release asset is pinned and hash-bound, so the tree is not changed; the launcher
replaces the secrets in the installed copy.

**Since native 0.2.25 (Pi Web 0.25.0) Pi Web rotates them too.** Its `bin/pi-web.js` runs
`bin/rotate-preview-secrets.js` right before it starts Next, on every start (upstream `cf3ebfb` for the
manifest, `0f36ef55` for both files), and refuses to start when it cannot (`Cannot start pi-web safely.
.next/<file> is missing | could not be read | has an unexpected format | could not be replaced`). It needs
`server/preview-props.json` to be there; the installer checks for it after a build and in a prebuilt tree. The
kit's step below stays for this release as a second, independent guard: `pi-web-start.sh` runs the kit's helper
first, then Pi Web's own rotation replaces the values once more. They accept each other's files (upstream writes
compact JSON, the helper keeps the style it finds, both write 0600), so neither stops the other, and a file either
of them cannot use still stops the start. `tests/pi-web-preview-live.mjs` section D runs the two one after the
other on a real tree. A later release can retire the kit's helper once Pi Web's own rotation has been used on the
platforms for a while.

**What the installer does.**
- `rootfs/bin/pi-web-rotate-preview.mjs`, installed into `$PI_AGENT_HOME/bin` by the wire stage
  ahead of the start script, rewrites both files with fresh random values, the same in both
  (`crypto.randomBytes`: id 16 bytes, signing and encryption keys 32 bytes, hex, the lengths
  Next generates). The rest of both files is kept. Both are read and checked before anything is
  written. Each new file is written next to its target, owner-only (0600), and renamed into
  place, so a reader never sees half a file; a symlink is followed. A build without
  `server/preview-props.json` (Next 16.3) rotates the manifest alone. Two launchers that overlap
  each replace a file as a whole (their temp names are unique); the two files can then hold
  different runs' values, and neither holds a published one. If the second of the two renames
  fails after the first worked, the start is refused and the files can disagree until the next
  start, which rotates both again.
- `pi-web-start.sh` runs it, with the install's own node, right before it starts pi-web, on
  every start and on both launch paths: through the Omnigent launcher shim and as a direct
  `node pi-web.js`. systemd, launchd and `pi-agent start` all run this script. It looks for the
  Pi Web tree first, before either path; a tree it cannot find ends the start with exit 127 and
  `pi-web: cannot find pi-web.js under ...`, also when the shim is installed (before this step
  only the direct path looked, and the shim was started without anyone knowing which tree it
  would serve).
- **It fails closed, with no switch to turn it off.** When the secrets cannot be replaced the
  script prints `[pi-web] refusing to start: ...` and exits 1; neither the shim nor pi-web runs.
  A helper that exits 0 without printing its success line
  (`pi-web-rotate-preview: rotated ...`) counts as a failure too.
- It never prints, logs or returns a secret. Its one failure line is a fixed phrase and an
  allow-listed error code, never a path or a file's content:
  `pi-web-rotate-preview: <file> is missing | cannot be read | is not valid JSON | does not have
  the three preview-mode keys | cannot be replaced (EACCES, ENOSPC, EROFS, ...)`. The start log
  carries that one line and the helper's exit code; a Node warning or a shell error printed next
  to it, which could name a path, is left out.

**If a start is refused.** Read the line after `refusing to start:`.

| it says | cause | what to do |
|---|---|---|
| `pi-web-rotate-preview.mjs is missing` | the start script was updated without the helper (a hand copy) | run `./install.sh wire` from the matching source |
| `prerender-manifest.json is missing`, `... is not valid JSON`, `... does not have the three preview-mode keys` | the Pi Web tree is damaged, or is a build this helper does not know | `./install.sh piweb` for a damaged tree; for a newer build, update the helper first |
| `... cannot be replaced (EACCES)`, `(EROFS)`, `(ENOSPC)` | the user that runs pi-web cannot write to `.next` or `.next/server`: another owner, a read-only mount, or a full disk | fix the ownership, the mount or the space; do not skip the step |
| `(helper exit 127): no message from the helper` | the install's own node (`$PI_AGENT_HOME/node/bin/node`) is missing or cannot run | `./install.sh node` |
| `pi-web: cannot find pi-web.js under ...` (exit 127; this line has no `refusing to start:`) | no Pi Web tree under `$PI_AGENT_HOME/piweb` | `./install.sh piweb` |

The service retries by itself: systemd every 3 seconds (`Restart=on-failure`), launchd every 10
seconds (`KeepAlive`). A condition that clears on its own, such as a full disk or a mount that
comes late, therefore clears without anyone's help; one that does not shows up as a restart loop in
`journalctl --user -u pi-web.service` (Linux) or `$PI_AGENT_HOME/logs/pi-web.log`.

**What this does not cover.**
- A running server keeps the id it read when it started. After the first upgrade to a release
  with this step, restart pi-web once (`systemctl --user restart pi-web.service` on Linux, from a
  terminal on that machine, not from a conversation running on it); until then the old process
  still answers to the published id.
- Up to 0.2.24 (Pi Web 0.10.0) a pi-web started by hand (`pi-web`, `node .../bin/pi-web.js`) did not
  rotate: it used whatever the two files held. With Pi Web 0.25.0 it rotates by itself (above); the
  kit's helper is then not run, which is fine as long as Pi Web's own step works.
- The Omnigent shim runs the `realWeb` that the plugin recorded (`$PI_AGENT_HOME/data/omnigent-plugin/host.json`),
  falling back to a captured upstream launcher and then to the first `pi-web` on PATH. On an install made by this
  installer that is `$PI_AGENT_HOME/bin/pi-web`, which runs the tree the start script rotates. A `realWeb`
  that names another tree would run a tree this step did not touch.
- Only the two files above are known to carry the id. A Next that reads it from somewhere else needs
  this helper updated; the live test below shows it.

**Check.** After a start, both files were rewritten by it and are owner-only, and the start log
has one line `[pi-web] pi-web-rotate-preview: rotated prerender-manifest.json, server/preview-props.json`:

```
stat -c '%a %y %n' "${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}"/piweb/lib/node_modules/@agegr/pi-web/.next/{prerender-manifest.json,server/preview-props.json}
```

`tests/pi-web-preview-live.mjs` is the proof on a real prebuilt tree: it starts the real server
through the real `pi-web-start.sh` on a private copy and prints only status codes. With the id of
the published tree: 401 with a password set, 403 for an untrusted Host without one (the v0.2.17
launcher answers 200 to both). The id the server really holds still answers 200, so the test can
see a bypass, and after a restart the previous id answers 401. `release.yml` runs it on every tree
it packages, on that tree's own platform, before anything is published.

**Pi Web 0.26.1 (native 0.2.30).** Pi Web's own rotation is gone (upstream #2381): `bin/pi-web.js` starts Next
through `bin/next-server.js`, which drops the `x-prerender-revalidate` header before Next sees it, so through the
launcher even the id the server holds is refused (401 with a password set). `pi-web-start.sh` still rotates both files
at every start, as the second guard. `tests/pi-web-preview-live.mjs` now expects that refusal and starts Next once
without the launcher as the positive control (there the id in the files answers 200); `tests/piweb-same-origin-live.mjs`
checks the published id against the real build as well.

## 24. Omnigent's Antigravity conversations stop at agy's first-run wizard

**Symptom.** In Omnigent (agent `antigravity-native-ui`) a conversation starts and its runner
comes online, but the first message fails: `inner executor error: Could not deliver the turn to
the agy TUI: agy did not render the pasted message in its input box before submit`, with the tail
of agy's screen in the error -- "Choose your color scheme" and the list of schemes. Nothing says
why. `agy -p` and Agent Connect work normally on the same host. (When the tail shows your own message
in agy's input box instead, see section 28.)

**Cause.** agy 1.5.x opens a first-run wizard -- colour scheme, then "Terms of Service & Data
Use" -- unless `~/.gemini/antigravity-cli/cache/onboarding.json` says onboarding is complete. agy
writes that file when the wizard **starts**, every flag false, and flips the flags only when the
wizard is finished. A first run that stops early leaves a file that exists, parses and says "not
onboarded": a login abandoned at the colour-scheme screen, or any other `agy` start in that HOME
that did not run the wizard to its end, for example a non-interactive `agy -p` before the first
interactive start (which commands count was not tested one by one; Omnigent's own status probe of
agy is `agy models`, and `agy acp` is started by Agent Connect's Paseo provider, not by Omnigent).
Omnigent 0.16.0, 0.23.0 and 0.24.0 seed each conversation's isolated Gemini dir
from the real marker when one exists and from a synthetic all-true marker only when there is
none. Every conversation therefore inherits "not onboarded" and opens the wizard, which nothing
can answer on a host-spawned launch.

**Measured 2026-12-07 on four hosts** (Ubuntu x3, macOS arm64): the real marker was
`{"consumerOnboardingComplete": false, "enterpriseOnboardingComplete": false,
"onboardingComplete": false}` (113 bytes) on all four. On one of them, with a scratch
`--gemini_dir` and agy signed in: an empty dir opens the colour-scheme screen; the three flags
true go straight to the folder-trust prompt, which Omnigent answers itself; a copy of the real
all-false marker brings the colour-scheme screen back. Setting `colorScheme` in `settings.json`
does not help.

**What `omnigent-agy-onboarding-patch.py` does.** It changes one condition in
`_seed_isolated_agy_onboarding_marker()`: the real marker is reused only when agy itself recorded
`onboardingComplete: true` (a user who finished the wizard keeps their real marker, with its
auth-flow state, in every conversation); otherwise the synthetic marker is written, exactly as
when the file is absent.

**What that means for the user, stated plainly.** The "real marker" is the one in the HOME the
Omnigent host runs with: `$PI_AGENT_HOME/home` by default, the user's own HOME only after
`pi-agent-session-home enable`. Whenever it is not recorded
as complete, each Omnigent conversation gets its own marker,
`{"consumerOnboardingComplete": true, "enterpriseOnboardingComplete": true,
"onboardingComplete": true}`, so agy skips its whole first-run wizard **inside those
conversations**, the "Terms of Service & Data Use" screen included. The user is not shown that
screen there and nothing waits on it. Upstream already does exactly this when the real marker
file is **absent**; the patch only extends it from "marker absent" to "marker present but
unfinished" (before, such conversations were broken instead: the first message never arrived).
Where agy records the data-use choice, on the Google account or in a local file, was **not
verified**, so this document does not say that it is kept on the account, and **which data-use
setting applies when the screen is skipped was not determined**. A terminal `agy` is not
affected: it still shows the wizard until the user completes it there. Once it has been completed
**in the HOME named above**, that marker is complete and is copied; completing it in another HOME
changes nothing for Omnigent. The patch only reads the marker and never writes in `~/.gemini`
(launching the managed `agy` does: `docs/ANTIGRAVITY.md`, "What a launch writes").

**Recommended:** run `agy` once in that HOME and answer the wizard yourself:
`env HOME="$HOME/.local/share/pi-agent/home" ~/.local/share/pi-agent/bin/agy`. **Owner decision
(2026-12-15): this behaviour ships.** The alternative, not implemented, is to fail the launch of an
Omnigent Antigravity conversation with exactly that instruction ("run `agy` once in a terminal")
instead of seeding a complete marker. It would keep the choice with the user, at the price of a
conversation that cannot start until they have done it.

Like the Pi model-options patch (section 21) it is version-gated (0.16.0, 0.23.0 and 0.24.0 were read and
run against it; any other release is reported and skipped), anchored on the exact function and
condition, idempotent, keeps `bridge.py.orig`, checks that the patched text parses and defines
both functions before anything is written, only patches an omnigent under `PI_AGENT_HOME`
(`--site-packages` names a directory directly and bypasses that guard; it is for tests and builds),
and never fails the service. The new file goes to a uniquely named temporary file in the same
directory with the original's mode, is synced and renamed over the old one, so neither a reader
nor a concurrent run sees a partial file; `bridge.py.orig` is created exclusively from the bytes
that were analysed, and a symlink at that name makes the patch refuse. `pi-web-start.sh` applies
it at every start, under the omnigent tool's own interpreter, through the one step
`omnigent-apply-patches.py` ([OMNIGENT-PATCHES.md](OMNIGENT-PATCHES.md)), and `install.sh wire` installs the
file. On a fresh install the plugin installs omnigent after the start script has run; the hook of
section 21 then applies the patch right after that installation, and also when the plugin
reinstalls omnigent in place.

**A host that is already running does not need a restart, but it gets slower to start
conversations.** Omnigent's runner zygote fingerprints every `*.py` of the omnigent package when
it starts. Patching `bridge.py` under a running host changes one, so the zygote refuses its next
fork ("omnigent changed on disk after the zygote imported its graph; refusing to fork a
mixed-version runner"), the host logs a WARN and launches every later runner by direct spawn for
the rest of its life (Omnigent's own fallback for an in-place change; the same line is in this
machine's host log from 2026-11-23 after an earlier one). New conversations then read the patched
file from disk and work, but each runner and harness pays the full import cost instead of sharing
the zygote's pages. Measured 2026-12-07 on an Ubuntu laptop whose host had started the night
before: a new Pi conversation came online in 5 s, runner 130 MB plus harness 96 MB resident,
against 45-69 MB and 14-20 MB for runners forked from the zygote earlier. Conversations that were
already running are not touched. A restart of the host brings the zygote back, and it stops every
conversation that host is running, so do it when none is. On a machine that is already short of
memory, count about 150 MB more per new conversation until then.

**A host that an earlier version of the script patched works as it is; there is nothing to
refresh.** The first version's helper text differs from the current one in two defensive guards
(a regular-file check and a broad `except`, so that a FIFO, a directory or a deeply nested file
at the marker's path cannot block or break a conversation's start) and in its docstring. The
script treats such a file as "already patched" and does not rewrite it.

**One sentence in that first docstring is superseded by this section.** The first helper's
docstring sits inside `bridge.py` on the four hosts that were patched by hand, and in the test
input `tests/fixtures/agy-bridge-0.16.0-excerpt.patched-first-helper.py`. It ends with "it
accepts no terms and no data-use choice for anyone". Read that as superseded by "What that means
for the user, stated plainly" above. The behaviour is identical in both texts (the helper only
decides which marker a conversation starts from; when the real marker is not complete that gives
the conversation a complete marker, with the consequences stated above), but the sentence reads
as a reassurance that is not accurate. A host that still carries it behaves correctly and is
wrong in that comment only. The fixture is a historical test input, the exact output of the
first script, used to prove the "already patched" case; it keeps that sentence on purpose and
its bytes must not be edited.

**Refreshing puts the corrected text in place; do it when the host is about to be restarted
anyway.** Rewriting `bridge.py` has the zygote consequence above (the host's runner zygote
refuses forks until the host restarts), so refresh a host only when it is about to restart. The
result is byte-identical to a patch of the pristine file (`tests/omnigent-agy-onboarding-patch.sh`
section F checks this). Restore through a new file (never write into the old one) and only from
a `bridge.py.orig` that is this release's pristine file; RECORD lists its hash. Every step below
runs only if the one before it succeeded, so pasting the whole block is safe: a missing or
mismatching `bridge.py.orig` stops it before anything is restored. It does not use `set -e`, so
a pasted block cannot close your shell.

```sh
PA=$HOME/.local/share/pi-agent                  # the Pi Agent home of this host
TOOL=$PA/data/omnigent-plugin/uv/tools/omnigent
SP=$(ls -d "$TOOL"/lib/python3.*/site-packages | tail -1)
D=$SP/omnigent/harnesses/antigravity_native
# 1. bridge.py.orig must exist and be the pristine file of the installed release (RECORD lists its
#    hash). A missing file or a mismatch ends in exit status 1 and nothing below runs.
[ -f "$D/bridge.py.orig" ] && "$TOOL/bin/python" - "$SP" <<'EOF' &&
import base64, hashlib, sys
from pathlib import Path
site = Path(sys.argv[1])
rel = "omnigent/harnesses/antigravity_native/bridge.py"
record = next(site.glob("omnigent-*.dist-info/RECORD")).read_text()
want = next(line.split(",")[1] for line in record.splitlines() if line.startswith(rel + ","))
have = "sha256=" + base64.urlsafe_b64encode(hashlib.sha256((site / (rel + ".orig")).read_bytes()).digest()).rstrip(b"=").decode()
print("bridge.py.orig is this release's pristine file" if want == have else "bridge.py.orig does NOT match RECORD -- do not restore it")
sys.exit(0 if want == have else 1)
EOF
# 2. only then: restore it through a new file, and patch again
cp "$D/bridge.py.orig" "$D/bridge.py.restore" &&
mv "$D/bridge.py.restore" "$D/bridge.py" &&
"$TOOL/bin/python" "$PA/bin/omnigent-agy-onboarding-patch.py" --tool-dir "$TOOL"
```

**Check.** `grep -c _real_agy_onboarding_is_complete
data/omnigent-plugin/uv/tools/omnigent/lib/python3.*/site-packages/omnigent/harnesses/antigravity_native/bridge.py`
is 0 for an unpatched omnigent and 2 for a patched one (either helper text).
`tests/omnigent-agy-onboarding-patch.sh` (in CI) runs the patch against excerpts of the validated
releases (0.16.0, 0.23.0, 0.24.0), against the complete `bridge.py` of 0.23.0
(`tests/fixtures/omnigent-0.23.0`), and against the pristine file of the installed one when there is one.
`tests/omnigent-agy-model-switch-patch.sh` pins that the model-switch patch and this one give the same
`bridge.py` in either order. It covers the case
that shows the bug without the patch; a FIFO, a directory and a deeply nested file at the marker's
path; a bridge.py that is not UTF-8; names planted beside the file; the file's mode; four
concurrent runs; a file written by the first version of the script; and the refresh above.

**Not covered here.** On Linux, Omnigent 0.16.0 decides whether the `antigravity-native` engine
is configured from two token files only (`~/.gemini/oauth_creds.json`,
`~/.gemini/antigravity-cli/antigravity-oauth-token`). An agy login kept in the OS keyring is
invisible to it and the server refuses to create the conversation (`harness_not_configured`,
HTTP 412). agy writes the token file instead when `SSH_CONNECTION`, `SSH_CLIENT` or `SSH_TTY` is
set where it runs, which is also why one host can be signed in by file and another by keyring
(google-antigravity/antigravity-cli issue 1336 describes the same). What to do about it is in
`docs/ANTIGRAVITY.md`, "Sign in". Done once, on an Ubuntu desktop on 2026-12-07, with
`SSH_CONNECTION` and `SSH_CLIENT` set and no D-Bus session in the environment: agy wrote
`antigravity-oauth-token`, the login in the keyring stayed, and Agent Connect went on using it.

On a host without a keyring agy 1.5.25 turns to the file by itself. Seen on 2026-12-15 with
`agy models` in an empty HOME, without any `SSH_*` variable, on a private message bus that has no
keyring service: the log says `Failed to load stored token from keyring, falling back to file: The
name org.freedesktop.secrets was not provided by any .service files`, and an unusable file placed
there was read (`failed to unmarshal token`). With `SSH_CONNECTION` set it says `Using file-based
token storage because SSH session detected`. Not tried: a whole sign-in on such a host, WSL2, and a
host without any message bus.

## 25. An Omnigent Antigravity conversation stays "running" and never shows agy's answer

**Symptom.** Past the first-run wizard (section 24) the conversation no longer fails, yet it never
completes: agy's own terminal shows the message and its answer ("OK"), but in Omnigent the session
stays `running` with the user message pending and no error, for as long as one waits (6 minutes
measured). The runner log (`~/.omnigent/logs/runner/runner-<session>-*.log`) says
`delivered turn via TUI injection`, then `agy cold-start: pane agy found for target=main but no
source attributes a port for ANY agy (restricted /proc)`, on a host with more than 32 loopback
listeners `agy port discovery fallback: 53 loopback listeners exceed the 32-probe cap; probing the
lowest 32 only`, and `Antigravity cold-start: agy did not expose a ready model catalog within 20s`.

**Cause.** Omnigent mirrors an agy conversation by reading agy's local connect-RPC server. It finds
agy with `pgrep -f bin/agy` (documented as matching "the agy binary path, `.../bin/agy`"), then asks
that process for its loopback listeners, or reads the bind line in the `--log-file` it passed, and
sends the `--csrf_token` it passed. `rootfs/bin/agy` ended in `exec "$BIN" "$@"`, so the running
process's argv[0] was `<install>/clis/antigravity/current/agy`, which that pattern does not match.
`pgrep` returned the tmux server (its own command line holds the agy command) and a shell, no port
could be attributed, and the fallback probes loopback listeners without the token, lowest 32 only.
Having fewer than 32 listeners does not help: the probe is refused without the token.

**Fix.** `exec -a "$SELF/agy" "$BIN" "$@"` runs the same pinned binary with the wrapper's path as
argv[0]. The file that runs, its arguments and exit status are unchanged; `ps` shows
`<install>/bin/agy ...`. `tests/agy-wrapper-argv0.sh` checks this with a copy of `sleep` standing in
for agy (an ELF keeps its argv[0]), plus a control started the old way, and fails on the old wrapper.

**Measured 2026-12-07.** Three hosts (53, 20 and 31 loopback listeners) show the same runner-log
signature; on the first, agy's own pane showed the answer 44 s after the message while the
conversation stayed `running`, and `pgrep -f bin/agy` listed only the tmux server and a shell while
the real agy process held two loopback ports. On an Ubuntu laptop (38 listeners) Omnigent's own steps
were replayed in scratch directories (`seed_isolated_agy_home`, `build_agy_launch`, a private tmux
pane, `resolve_cold_start_agy_rpc_port`, `inject_user_message_via_tui`): with the old wrapper the same
two warnings and no port after 20.7 s; with the new one the port in 2.8 s, a model catalog of 12
keys, the turn delivered, `conversation_id_owned_by_pid` confirming the id agy wrote to disk, and
`GetCascadeTrajectorySteps` returning `USER_INPUT` and `PLANNER_RESPONSE` steps that contain `OK`. So
agy 1.5.25 and Omnigent 0.16.0 agree on the RPC the reader uses; only the process match was broken.

**Installed copies.** `install.sh antigravity` records the installed wrapper's sha256 in
`clis/antigravity/agy.sha256` and refuses to replace a wrapper that no longer matches it
("user-modified ... preserved"). A host that gets this change by hand has to update that receipt as
well. The wrapper is bound by the frozen installer lock, so this needs the candidate re-frozen.

**Check.** With an Antigravity conversation open: `pgrep -f bin/agy` must list a process whose name
is `agy` (`ps -o comm= -p <pid>`), not just tmux.

## 26. "managed agy changed": agy replaced its own pinned binary

**Symptom.** Antigravity worked, then stops on a host where nobody changed anything. The managed
command prints `pi-agent: managed agy changed; reinstall the pinned version with install.sh
antigravity` and exits 1. It is easy to mistake for a lost Google login, because of where it shows:

- Omnigent on macOS asks agy itself (`agy models`), so the host reports `antigravity-native` as not
  configured and the server refuses a new conversation with HTTP 412 `harness_not_configured`.
- Omnigent on Linux looks only at agy's login files, so the host still reports the engine as
  configured; the conversation fails when agy is launched.
- Agent Connect shows its Antigravity provider in error (`ACP connection closed`).

**Cause.** agy 1.5.25 updates itself. At launch it looks for a newer version in the background and,
when it can write the directory that holds its file, renames that file to `agy.<timestamp>.old` and
puts the newer one in its place. `agy update` does the same on request. The wrapper's SHA-256 check
then refuses the new file at every later launch (a new file is always checked; only the file that
passed the last check is not read again). The launch that triggers the update still works, so
whoever tests at that moment sees a healthy host.

**Measured 2026-12-15.** On a Mac (arm64) the file had been replaced on 2026-12-08 and nobody had
noticed; on three Ubuntu hosts it was replaced within about a minute of each other, each time during
a test conversation. On scratch copies of the Linux x64 binary:

| command | directory | `AGY_CLI_DISABLE_AUTO_UPDATE` | the pinned file |
|---|---|---|---|
| `agy models` | writable | `1` | replaced by 1.5.31 within 27 s |
| `agy models` | writable | `true` | kept (watched for 107 s); agy's log: `Auto-update disabled via environment variable` |
| `agy models` | mode 0555 | not set | kept (watched for 108 s); agy's log: `is not fully accessible (readable: true, writable: false), skipping update` |
| `agy update` | writable | `true` | replaced: this command ignores the variable |
| `agy update` | mode 0555 | `true` | kept; exit 1, `Error: directory ... is not fully accessible` |

**Fix.** `install.sh` leaves every Antigravity release directory without write permission (0555), and
closes one that an earlier installer left writable when the stage runs again. The wrapper sets
`AGY_CLI_DISABLE_AUTO_UPDATE=true`; `1` does not work. `tests/antigravity-installer.sh` runs the real
stage with a stand-in that updates itself the same way, and fails if either half is missing; the
macOS installer job runs `agy update` on the real binary and requires it to fail. The stage downloads
nothing when the release it would install is already there and its file still has the pinned hash, so
running it again is cheap.

**A host that is already broken.** Run `./install.sh antigravity`: it installs a fresh verified copy
and keeps the changed one for inspection. Agent Connect may go on showing the old provider state until
it is stopped and started once.

**Check.** `stat -c %a ~/.local/share/pi-agent/clis/antigravity/current/` (Linux) or
`stat -f %Lp ~/.local/share/pi-agent/clis/antigravity/current/` (macOS) prints `555`, and
`~/.local/share/pi-agent/bin/agy --version` prints the pinned version. To make the wrapper read the
whole file again although nothing seems to have changed, delete
`~/.local/share/pi-agent/clis/antigravity/verified` first.

**Side effect.** Deleting an old version directory, or the whole install, first needs
`chmod -R u+w ~/.local/share/pi-agent/clis/antigravity`.

**Not covered here.** Root ignores directory permissions: an install run as root is protected from the
update at launch only. The measurements are for 1.5.25; a newer pinned agy has to be measured again.

## 27. Omnigent cannot be set up on a new installation of 0.2.9 to 0.2.17

**Symptom.** Pi Agent was installed on this machine for the first time, and Settings → Omnigent
reports missing dependencies. No server can be connected. `data/omnigent-plugin/state.json` says
`phase: error`, `DEPENDENCIES_MISSING`, on Linux and WSL2 with the reason `unsafe-source-file`.
The message recommends `pi-omnigent repair --update`; that fails in the same way. The folder
`data/omnigent-plugin/uv` does not exist.

A machine that already had Omnigent from Pi Agent 0.2.7 or earlier is not affected. One that
started with 0.2.8 works until it is upgraded, because the plugin of 0.2.8 has no guard yet (read in
the source, not tried).

**Cause.** Two changes that are each right on their own:

- Since 0.2.8, `omnigent/venv/bin` is on Pi Web's PATH. That is the venv in which the installer
  proves that the pinned omnigent can be installed. Agent Connect needs it there: it reads the
  Omnigent config with the Python that lies next to an `omnigent` command.
- The Omnigent plugin takes the first `omnigent` that it finds, if that answers `--version`, and
  installs its own under `data/omnigent-plugin` only if it does not. From 0.3.35 (0.2.9) it also has
  a guard, which accepts an omnigent without the maintenance patch only where the plugin installed
  it.

So a new installation offered the installer's copy, the plugin never installed its own, and the
guard refused what it had been given. On Linux the first thing it objects to is that uv hard-links
the files of that venv with its cache (section 22). `repair --update` renews only a copy that the
plugin installed itself.

No test saw it. They start Pi Web and ask for its pages, and the plugin answers there with its name
and version whether it can be used or not.

**Measured 2026-12-16** on an Ubuntu 24.04 laptop: the public 0.2.17, installed as the README says
into an empty folder, failed as above, before and after a start of Pi Web. (0.2.9 to 0.2.16 have the
same two pieces in their source; they were not installed for this.) 0.2.18 was then installed over it.
44 seconds after the next start of Pi Web the plugin had its own copy, with both patches of sections 21
and 24, and `needs-login` without an `issue`.

**Fix (0.2.18).** The omnigent stage replaces the commands `omnigent` and `omni` of that venv with a
script. It runs the plugin's own copy, and while there is none it says so and exits with 69. So the
plugin finds no Omnigent and installs its own when Pi Web starts, as up to 0.2.7. The venv stays on
PATH and its Python stays where it was, so nothing changes for Agent Connect. The first host also
starts with both patches (sections 21 and 24).

**A machine that has the problem.** Install 0.2.18 or later over it and restart Pi Web, on Linux
with `systemctl --user restart pi-web.service`. The plugin then downloads and installs Omnigent in the
background. That took less than a minute here; until it is done, Settings still shows the old message.
Then connect in Settings → Omnigent.

**If that installation is interrupted** (Pi Web restarted again, the computer switched off), the next
start of Pi Web does it again. That needed a change of its own, because uv goes on in the environment
that the interrupted installation has left:

- Stopped during the download, it then writes `#!…/bin/python3` into the commands where it writes
  `#!…/bin/python` in a new environment. The guard accepts only the second
  (`unsupported-python-console-script`), and as there is a command now, the plugin would not install
  it again.
- Stopped while it copies the packages, uv fails the next time, and in some cases every time.

So the overlay of section 21 lets the plugin install as before, and where that fails or leaves a
refused command, it has uv build a new environment, with `--force`. Not every time: when two processes
install at the same moment, a forced build takes the environment away from the other one.

`pi-omnigent repair` does the same work as `pi-omnigent install-dependencies`, but not beside an
installation that Pi Web is doing: until that has finished, `repair` stops at once with
`OPERATION_BUSY` (exit status 1) and has to be typed again later. `install-dependencies` does not
check in plugin 0.3.44 (0.2.18); the plugin of 0.2.19 (0.3.45) takes the same lock for it and answers
`OPERATION_BUSY` too. Beside an ordinary first installation both end with a copy that the guard accepts. After an
interrupted installation both take the forced path, and then the environment can be left half removed
(`omnigent --version` fails with `ModuleNotFoundError`) while Pi Web shows `DEPENDENCIES_MISSING`.
With the plugin's guard both calls then reported a failure; with the guard replaced by a stub, one of
them reported success. This was measured in the seventh and eighth AI reviews with a stand-in for
Omnigent, not with the real one. `pi-omnigent repair --update` builds the environment anew. So type
`repair`, not `install-dependencies`, while Pi Web may be installing, and type it again when it
answers `OPERATION_BUSY`.

**What it costs.** The plugin's copy takes about 1.1 GB under `data/omnigent-plugin`, half of it uv's
cache. An installation in which Omnigent works already has it.

**Check.** `~/.local/share/pi-agent/omnigent/venv/bin/omnigent --version` prints a version when the
plugin has its own copy, and otherwise "Omnigent is not installed yet".
`~/.local/share/pi-agent/bin/pi-omnigent status` then says `needs-setup` or `needs-login` on a machine
that has not been connected yet, and no `issue`. `pi-omnigent repair` installs the copy without Pi Web;
its exit status is 1 as long as Omnigent is not connected to a server.

`tests/omnigent-fresh-install.sh` runs the real installer stage, the real plugin and the real lookup
of Agent Connect with a stand-in for uv, and shows as a control that the plugin takes the command
that uv writes. The macOS installer job and the Ubuntu acceptance let the plugin install the real
omnigent and require that its guard accepts it; the macOS job does it a second time over what an
interrupted installation leaves.

**Not covered here.**

- An install root with more than 74 characters. uv then puts a shell script in front of its Python
  commands (measured with uv 0.12.10), and the guard refuses that with
  `unsupported-python-console-script`. The default location is short enough. The installer does not
  check the length.
- **An install root with a blank** (a space or a tab) in its path, or in `PI_AGENT_DATA_DIR`. Omnigent cannot be
  set up or run from such a folder, and the other stages can. Since 0.2.19 `install.sh` looks at the stages that a run is
  about to do, first of all, before it changes or downloads anything. A run that has the stage `omnigent` is refused, and the
  default list has it: the message names the stage, the variable that holds the blank, the reason, that every other stage
  works in such a folder, and the same run without `omnigent` as a command to type (the Antigravity that a new installation
  adds by itself is left out of that list and named under it, because a stage that is named on a command line is
  required). A run without that stage, `./install.sh wire` for one, goes on and says once that the path has a blank and
  that Omnigent cannot use it. A line break in either path is refused for every list: it cannot be written into a unit
  file. The first candidate of 0.2.19 refused every run over such a root, so a person who never uses Omnigent could not
  update either; `fetch`, `wire` and `service` worked as soon as that check was taken away, and
  `tests/omnigent-fresh-install.sh` section D runs them. The `service` stage writes the root into its unit files in double
  quotes when it has a blank, because systemd splits `ExecStart=` and `Environment=` at blanks (`Invalid environment
  assignment`, `Command ... is not executable`, measured with `systemd-analyze --user verify`); over a root without a blank
  the files are what they were. Until 0.2.18 the installer did not look at the path, and Omnigent then could not be set up.
  Why it cannot, measured with uv 0.12.10, the plugin of this release and Omnigent 0.23.0 over a scratch root with a
  blank, in two ways that are each enough. The plugin runs `uv tool install --constraints
  <root>/omnigent/requirements.lock omnigent==0.23.0` itself, when Pi Web starts (the kit's patch adds the option and
  `pi-agent-env.sh` gives it the path), and uv splits the value of `--constraints` (and of `-c` and `UV_CONSTRAINT`) at the
  blank and looks for the part before it: `File not found`, or `failed to read from file` when that part is a folder.
  The plugin reports only "Omnigent dependency installation failed". With the constraints left out uv installs
  Omnigent, but writes its command as a shell script, because a `#!` line cannot hold a path with a blank, and the guard
  refuses that: `MAINTENANCE_PRESERVATION_REQUIRED`, reason `unsupported-python-console-script`. No stage of the installer
  passes a constraints file to uv, so there is nothing it could hand over in another way (the stage `omnigent` gives uv the
  lock as a file name, which uv does not split; with the check taken out that stage ran to the end, but all it leaves is
  the hand-over to the plugin's own copy, and that copy cannot be installed). A root with a blank and a data directory
  without one did pass the guard in the same measurement, but only with the constraints left out, and the service units do
  not carry `PI_AGENT_DATA_DIR` (their `Environment=` holds `PI_AGENT_HOME`), so that combination is not supported.
  Not run over a root with a blank: the stages `piweb`, `clis`, `shared`, `paseo` and `antigravity`, which download, build
  and run npm; a static read of `install.sh` found no path that is used without quotes. The Mac package runs the default
  list and so is refused as the installer is; its default root is under the home folder. `tests/disk-preflight.sh` section K
  runs the refusal and the warning, and the quoting of the unit files.
- An install root reached through a symbolic link, for example `~/.local/share/pi-agent` linked to
  another disk. uv writes the path as it is spelled, the plugin finds its Python through the resolved
  path, and the guard refuses the command for the same reason, after the whole download. Install to
  the real path instead. Seen in the seventh AI review with real uv, the real plugin and guard and a
  stand-in for Omnigent; not with the real Omnigent.
- An Omnigent of your own in `/usr/local/bin`. The plugin looks there before it looks for its own copy
  (read in the source, not tried), and the guard refuses it. One in `~/.local/bin` is not in the way.

## 28. Omnigent 0.16.0: four things that do not work in its Antigravity, Codex and Pi conversations

Found on 2026-12-17, after the first two were reported from a phone. All four are in the Omnigent that
0.2.18 installs (0.16.0); none is new in 0.2.18, and none is fixed by it. 0.2.19 installs Omnigent 0.23.0
instead; the paragraphs below describe 0.16.0, and **What 0.2.19 changes**, at the end of this section, says
what the move ends, what it does not, and the one restart that each host needs.

**The model of an Antigravity conversation cannot be changed from the web page.** A server whose page
offers a model menu for these conversations (the page that comes with Omnigent has none; a server that has
one added it itself) shows it empty: "No usable
models are available for this session" and "Loading model… (current)". The page asks the host for the
list, and Omnigent 0.16.0 answers that model options are unsupported for `antigravity-native`. No
published Omnigent up to 0.26.0 can list or switch Antigravity's models from the page (read in the
packages 0.23.0 and 0.26.0); agy's own choice decides the model of every message. To change it, type
`/model` in agy, in the conversation's terminal. Omnigent types every message into that terminal, so
the messages after it get the new model (read in the code, not tried). On Omnigent 0.23.0 the kit's
`omnigent-agy-model-switch-patch.py` adds the host side (listing agy's models and switching one from
a server that offers a menu); the page that ships with Omnigent still has no such menu
([OMNIGENT-PATCHES.md](OMNIGENT-PATCHES.md)).

**A message sent from a narrow screen can be reported as not delivered although agy has it.** The
error is the one of section 24, `Could not deliver the turn to the agy TUI: agy did not render the
pasted message in its input box before submit`, but the tail of agy's screen in the error shows your
own message in agy's input box, not the wizard. Omnigent 0.16.0 looks for the first 24 characters of
the message's first line on one line of that box. agy wraps long lines, and in a terminal 48 columns
wide, as on a phone, a line of the box holds 22 Chinese characters, so a first line of 23 or more is
never found. Measured on 2026-12-17 by running 0.16.0's own check on the screen saved with the error,
48 columns wide: it fails. On screens rebuilt from it at 60, 80 and 120 columns it passes, and English
text passes at 48. On the host where it was reported, this happened in 2 of 6 starts of an Antigravity
conversation, both in the same conversation, the second time with the same message sent again.
Omnigent 0.23.0 joins the wrapped lines before it compares, and passes. What to do: on a phone, keep
the first line short and write the rest from the second line on, or use a wider window. With 0.16.0's
own check on screens rebuilt the same way, a Chinese first line passes when it fits on one line of the
box: up to 22 characters at 48 columns, 18 at 40 and 14 at 32 (half the width, less 2); from 52
columns on, any length passes. It needs at least 4 characters, or the check takes the next line. A message so long that agy's input box
scrolls (agy then shows how many more lines there are) may fail whatever its first line: 0.23.0 also
looks for the end of the message, 0.16.0 does not (read in the code, not tried). After the error the
message can still be in agy's input box, not sent: once agy went on with it about 12 seconds later,
and the log does not show what sent it; once nothing happened. So look at the conversation's terminal
before you send the message again; if it is still in agy's input box, Enter there sends it (not
tried).

**With session-home, Codex, Pi and Antigravity conversations do not get Omnigent's own tools.** After
`pi-agent-session-home enable`, and on a Mac after `pi-agent-session-home-macos enable` or `cutover`,
`~/.omnigent` is a link to the install's `home/.omnigent` (`docs/SESSION-HOME.md`). Omnigent 0.16.0 keeps the folders of these conversations under
`~/.omnigent` and refuses a folder with a link in its path for the files that hold its keys, a
protection against a link placed by another user. Their runner logs then say `Failed to start comment
relay ... refusing to use .../.omnigent: is a symlink`, and Omnigent's own MCP server, with tools such
as comments, other sessions, terminals and scheduled tasks, does not start in them. Claude
conversations keep their folders elsewhere and are not affected. Without session-home the host's HOME
is the install's own `home`, where `.omnigent` is a real folder, and nothing is refused (read in the
code). Measured on 2026-12-17 on one Linux host where session-home has been on since 2026-11-02; Macs
were not measured: the refusal is in 262 of 262 Codex, 58 of 59 Pi and
6 of 6 Antigravity runner logs and in none of 215 Claude logs; 52 of 58 Codex conversation folders
record Omnigent's MCP server as failed to start, the other 6 have no entry for it. Omnigent 0.23.0
builds these folders from `OMNIGENT_DATA_DIR`, which the plugin sets to the real folder, so the check
would no longer meet the link (read in the code, not tried on a host).

**The instructions of an Omnigent agent do not reach Antigravity or Pi.** The runner log says `agent
instructions not delivered`, with `harness=antigravity-native` or `harness=pi-native` and
`delivery=not-delivered`. Omnigent 0.16.0 gives them to neither engine; 0.23.0 gives them to Pi, and
0.26.0 to both (read in the packages).

**What 0.2.19 changes.** The kit installs Omnigent 0.23.0, the release that its Antigravity model switching is
written for: a server on 0.23.0 forwards a model change to the host (a `model_change` event), and the kit's patch makes
the host answer it. Four
places must name the same release or something fails further on: `lib/pins.sh`, the hash lock
`vendor/omnigent-requirements.lock`, the plugin's own pin and the release its maintenance guard accepts, and
`tests/omnigent-pin-consistency.sh` says which pair is wrong (the plugin's Omnigent is installed with `--constraints`
of that lock, and the lock pins `omnigent==`, so a plugin pinned to another release gets uv's "no solution" and no
Omnigent at all). For the four limits above:

- *A message from a narrow screen reported as not delivered: ended by 0.23.0.* It joins the wrapped lines before it
  compares (see the paragraph above). Tried on a test bed on 2026-12-17 with Omnigent 0.23.0 and a real agy in a
  terminal 48 columns wide, with a first line of 39 Chinese characters (76 columns wide): "delivered turn via TUI
  injection", no "did not render", and agy answered. One message of one kind, not from a phone.
- *Codex, Pi and Antigravity conversations without Omnigent's own tools, with session-home: ended by 0.23.0, as
  long as the host has a real `OMNIGENT_DATA_DIR`.* 0.23.0 builds the folders of these conversations below
  `OMNIGENT_DATA_DIR` (0.16.0 used `~/.omnigent`) and refuses a link anywhere in the path of one. The plugin starts
  the host with `OMNIGENT_DATA_DIR` set to the install's own `home/.omnigent`, a real folder, so the link at
  `~/.omnigent` is never met; it stays for what still goes through it. Tried on a test bed with Omnigent 0.23.0 on
  2026-12-17, in an Antigravity conversation, with a link as `home/.omnigent`: with the link alone the runner logged
  "Failed to start comment relay … refusing to use …: is a symlink" and no Omnigent MCP server started; with
  `OMNIGENT_DATA_DIR` pointing at the real folder as well, as the plugin sets it, it logged no refusal and Omnigent's
  MCP server started. Codex and Pi conversations go through the same check and were not tried, and no real host
  was: that is what `pi-agent doctor` is for, below.
- *Choosing the model of an Antigravity conversation: not ended by 0.23.0.* The web page that comes with 0.23.0, and
  with 0.26.0, has no model menu for Antigravity (read in the packages); a server whose page has one has added it
  itself, with its own page and routes. The host side of that, in the kit's patch, is another change than the ones this
  section describes; what a server has to offer is under **What a server has to offer, and what follows it**, below.
- *The instructions of an Omnigent agent: Pi gets them from 0.23.0, Antigravity does not until 0.26.0* (read in the
  packages). A patch of another change of this release writes them for Antigravity on 0.23.0.

**The one restart.** A running host keeps the code it started with, so after the upgrade it still runs 0.16.0 until
it is restarted, and the restart ends the conversations that are running on it: do one host at a time. The plugin
(0.3.46-antigravity.0 in 0.2.20, which is the code of the 0.3.45-antigravity.0 that 0.2.19 bundled with its documents cleaned;
`candidate-packages/manifest.json` names its source commit) replaces its own Omnigent only when no
process runs from it and the disk has the room: the old copy, a new copy (at least 600 MiB), the copy that an earlier
replacement still keeps (see "The way back to 0.2.18") and 1 GiB beside them, which is 2189 MiB free for the 565 MiB
environment of 0.16.0, of which no plugin has kept a copy (`replacementDisk` in its `src/upgrade.mjs`; the first
candidate of this release asked for 1 GiB only). "No process runs from it" is looked at again every second for up to
30 seconds, because a host that was just stopped needs a few seconds to leave, and what is still there afterwards is
named by pid and program. Otherwise the plugin leaves the old one in place and reports `OMNIGENT_UPGRADE_PENDING`,
which is a notice and not a failure, with the reason in its status (`upgrade.reason`: `low-disk` with the free and
needed sizes, `in-use` with the processes, `download-failed`, `verify-failed`, `rolled-back`, `rollback-failed`,
`replacing`, `newer-installed`, `copy-waiting` (an explicit `--update` while the old copy of an earlier replacement still waits
beside the tool folder), and for the two commands below `own-conversation`, `back-failed`, on a Mac `quit-by-hand` and, after a
rollback, `rollback-requested`) and the command that finishes it (its `docs/maintenance-preservation.md` has the table). A
failed automatic attempt is not repeated at every start: after `download-failed` the next one waits 10 minutes, after
`verify-failed` or `rolled-back` 6 hours, counted from the failure (a start that the wait blocks writes nothing, so a
Pi Web that is restarted every few minutes still gets its attempt when the wait ends; an attempt that was only
interrupted is no failure and starts no wait); `pi-omnigent repair --update` always tries.

*How the replacement is done, and what it risks.* The first candidate of this release ran `uv tool install --force`
over the working environment, which removes the environment and its launchers before it fetches the new packages: a
404 after the resolution, a network that goes away or a kill each left the host with no Omnigent at all (measured with
uv 0.12.10; the plugin 0.3.44 of 0.2.18 still works this way). The bundled
plugin fetches first. `uv pip install --target` into a scratch folder of hard links, deleted afterwards, fills the
plugin's own uv cache (with `--require-hashes` against the kit's lock when that is hash-locked and pins this release,
so that those downloads are checked against its hashes; with `--constraints` otherwise). Then it renames the old tool
folder to `uv/tools/omnigent.aside` (a rename, no copy), runs `uv tool install --force` offline from that cache
(`UV_OFFLINE=1`, `UV_LINK_MODE=copy`), runs the maintenance guard on the new copy, asks its launcher for the version
and has its own interpreter import what a host needs (`src/smoke.mjs`: the console script's entry point, what `omnigent
host` and the runner of every conversation load and what the plugin's own adapter takes from the SDK, 13 modules, run
with a throwaway home, configuration and data folder so that nothing of yours is read or written; a wheel set that
resolved to an incomplete environment passes the guard and the version and used to fail only when the first
conversation started, now it is `verify-failed` and names the module). Only a copy that passes all three is accepted,
and the old one is then **not deleted**: it is renamed to `uv/tools/omnigent.previous` and kept as the way back, about
565 MiB more on the disk (**The way back to 0.2.18**, below). A failed download changes nothing; a failure after the
set-aside puts the old folder and its two launcher links back; a process that was killed in between is finished or
undone by the next start, under the plugin's operation lock and after it has waited for uv's own lock.
`pi-omnigent install-dependencies` takes that lock too and can answer `OPERATION_BUSY`. The lock of a command that was
killed is free as soon as the kernel has released it, even while the killed process is still defunct (state Z in
`/proc/<pid>/stat`) because its parent has not collected it. An earlier build of the plugin (source commit 0aac105)
held the lock until the parent did, and the next command answered `OPERATION_BUSY` meanwhile (4.7 s in a rehearsal,
5.8 s when it was reproduced a second time). So the replacement and the restart are one step:

- *Linux.* `pi-agent restart`, typed in a terminal on that machine and not in a conversation that runs on it: the
  host runs inside Pi Web's cgroup (section 22), so it stops with Pi Web, and at the start the plugin finds nothing
  that runs from the old Omnigent and installs 0.23.0 (about 1.2 GB of new files; the old copy is kept as the way back,
  565 MiB more, until a host has connected from the new one). One thing can keep it pending: the MCP bridge of a native terminal (Claude Code) lives in a
  `tmux-spawn-*.scope` of its own, outlives the restart, belongs to a running conversation and counts as a process that
  runs from the old Omnigent; the notice then names its pid, and the replacement follows when that conversation has
  ended (read from the plugin's source and one live host's process layout; no real restart of Pi Web onto a replaced
  Omnigent was done). The command that does it by hand is `pi-omnigent repair --update`: after the disk has been
  checked it looks once, before it stops anything, for what the stop would not end (anything that runs from the old
  copy other than the plugin's own host, the pid in its receipt, and what runs below that host: a person's own
  `omnigent` command, another host, the MCP bridge of a native terminal); it then refuses, names the processes
  (`in-use`) and stops nothing, and a scan that cannot tell refuses as well. It also refuses (`own-conversation`) when it
  is typed inside a conversation that runs on that host, because stopping the host ends the command half way; it says
  that nothing was stopped and to run it in an ordinary terminal. What it cannot see is a command typed into the
  native terminal of a conversation (its tmux server left the host's process tree): from there the host is stopped and
  the command ends with it, and a process chain that cannot be read counts as "not below". Then it stops the plugin's
  own host (SIGTERM, up to 60 seconds, never SIGKILL), waits up to 30 seconds for what the host left behind, replaces
  the files, runs the guard and starts the new host. When the replacement is refused or fails, the plugin starts the
  old host again from its receipts and says so (`hostRestarted: true`); if that is impossible it says plainly that the
  host was stopped and names the command that starts it, `pi-omnigent repair`.
- *Mac.* The host outlives a Pi Web restart (section 21), so a restart of Pi Web alone leaves the upgrade pending, and
  files must not be replaced under a running host (its zygote then refuses new conversations, section 24). The plugin
  of 0.2.18 found its host through `/proc/<pid>`, which a Mac does not have (section 6); the plugin of this release
  proves its host without it, from its receipt (`host-process.json`) with `kill(pid, 0)` and `ps -ww -o
  stat=,uid=,lstart=,command= -p <pid>` (`TZ=UTC`, `LC_ALL=C`): a process that is not a zombie, belongs to this user,
  whose command line is `... omnigent host --server <server>` and whose start time is the one that the receipt
  recorded when the host was started. **A receipt without a start time proves nothing**, and the host that is running
  now was started by the plugin of 0.2.18, which read the start time from `/proc` and so wrote none on a Mac: while a
  live process holds that pid the adapter answers `HOST_PROCESS_MISMATCH` ("Could not confirm which process owns this
  host ..."), which the plugin turns, on a Mac, into the notice `OMNIGENT_UPGRADE_PENDING` with the reason `quit-by-hand`
  ("the plugin's host on this Mac was started by an earlier version of the plugin, which this version cannot safely recognize
  as its own. Quit it by hand once (the `omnigent host` process, for example in Activity Monitor), then run the same command
  again", in English, Traditional and Simplified Chinese; the first build of the plugin of this release answered the container
  text of `HOST_PROCESS_MISMATCH`, "have the container's host processes checked"). Nothing is signalled, stopped or changed,
  and the replacement stays pending. So the host is stopped by hand
  once, first, in a terminal on that Mac and not in a conversation that runs on it, one host at a time (the conversations
  on it end); a host that the new plugin starts records its start time, and the replacement after this one can use the
  command alone. (The scan for what still runs from the old copy reads one `ps -axww -o pid=,command=` list in Node and
  says "cannot tell", which refuses, when `ps` is missing, fails or is cut short. It counts a line whose first word is under the
  tool folder, and also a line whose first word is a Python (`python`, `python3`, `python3.12`, `Python`, `pythonw`) whose script,
  the first word after the interpreter's options (`-I -B`, `-W ignore`), is an absolute path under the tool folder or a link that
  leads there: the host is started as `<tool>/bin/python -I -B <tool>/bin/omnigent host ...`, and the interpreter of a framework
  build (python.org, Homebrew, the Xcode tools) starts again as `.../Python.app/Contents/MacOS/Python`, so that its line begins
  with that path. A tool path that is only a later argument (`vim <tool>/x`, `python -m pip install -r <tool>/x`) never counts. uv
  is not pinned to a managed Python by the plugin: it passes `--python 3.12` and a folder for the Pythons that it manages
  (`<state>/python`), so uv's own default applies (measured with uv 0.12.10 and `uv python find 3.12`: a Python that uv manages in
  such a folder wins over the system's, and with none there it answers the system's Python 3.12); on a Mac with a system or
  framework Python 3.12 and none in `<state>/python` the tool therefore runs from that interpreter, which is the case that the
  scan now sees.) The plugin's own notes say that all of
  this was run against the `ps` of a Linux machine and test doubles that print the Mac spellings, and that the BSD `ps`
  flags and the format of `lstart` were read from its manual: never on a real Mac. `A` is the install root,
  `$PI_AGENT_HOME`. **None of these steps has been run on a Mac.**
  1. `pi-agent stop`: Pi Web stops, and the host stays (section 21).
  2. `HOME="$A/home" OMNIGENT_CONFIG_HOME="$A/home/.omnigent" "$A/data/omnigent-plugin/uv/tools/omnigent/bin/omnigent" host stop`
     (section 5; with `PI_AGENT_DATA_DIR` set, its folder is the one that holds `omnigent-plugin`). That is the host of
     this install. The daemon of an existing installation (section 8) is another one, and is not stopped.
  3. Wait a few seconds, then look for what still runs from the old Omnigent: `ps -axww -o pid=,command= | grep -F
     "$A/data/omnigent-plugin/uv/tools/omnigent/" | grep -v grep` must print nothing. A `_zygote` child of the host that
     is still there is stopped the way section 21 says; files must not be replaced under it.
  4. `pi-omnigent repair --update`. It finds nothing running from the old copy, replaces it and starts the host.
  5. `pi-agent start`, then `pi-agent doctor` (a Mac has no `/proc`, so the doctor checks the folder
     `$A/home/.omnigent` and says so).

When the plugin has not done it, the installation says so at its end. After a run that included `fetch`, `wire` or
`service`, `install.sh` asks `pi-omnigent status` and, when the plugin reports `OMNIGENT_UPGRADE_PENDING`, prints three
warnings (four on a Mac, where the last one says that the host has to be stopped by hand before the command, as in the Mac
route above): which Omnigent is still installed and which one this kit expects (or, for a copy of the pinned release that
the plugin finds damaged, that it is damaged); the reason the plugin recorded, in its own words and in English (its
status has the English sentence in `hints.en` and a Traditional Chinese one in `message`; for example that the disk
has less than the room it wants, or that a process still runs from the old one), or that it has not tried yet and does
at the next start of Pi Web; and the command that does it by hand, `pi-omnigent repair --update`, or `pi-omnigent
repair` where the plugin names that one (after a replacement that could not be undone). The plugin makes a notice of
its own when it has recorded nothing (its `status.issue` then carries `derived: true`); the report does not take that
for a reason.
Until 0.2.19 the only trace was a line in `pi-omnigent status` and a warning in `pi-agent doctor`, after an
installation that had said "done". The report only reads, cleans what it prints of control characters, stays silent
when nothing is pending, there is no plugin, no node, or no answer within 45 seconds, and cannot make an installation
fail. `tests/omnigent-upgrade-report.sh` (in CI, 44 checks) checks it against answers written by hand and against the
pinned plugin's own `status` over a stand-in Omnigent 0.16.0, with a refusal for the disk recorded the way the plugin
records it; if the plugin changes the fields it answers with (`upgrade.code`, `upgrade.from`, `upgrade.to`,
`upgrade.reason`, `upgrade.command`, `upgrade.hints`, `issue.code`, `issue.derived`, `issue.message`), that test fails
instead of the report going quiet.

**The resume service must not cut that boot short.** On Linux `woow-native-connection.service` runs `pi-omnigent boot`
(`pi-agent-resume.py`) next to Pi Web's own boot worker, and both start within a second of each other. The plugin
replaces its Omnigent inside that boot, under the lock that serialises installs, and either of the two can take the
lock. Until 0.2.18 the service stopped its boot after 180 seconds, which was enough for a boot that took seconds.
Replacing Omnigent (uv fetches what changed and copies about 565 MB) can take longer, and a boot that is killed in
the middle leaves uv running on its own and the lock free: the next boot then starts a second install on the same
folder, and two installs on one folder take the environment away from each other and both fail (section 27).
So the service lets one boot run as long as its own budget (780 seconds, inside `TimeoutStartSec=900`) while the
Omnigent the plugin manages is not the release this install pins (read from the name of the `omnigent-*.dist-info`
folder and from the `omnigent==` line of `omnigent/requirements.lock`; nothing is opened), and keeps 180 seconds
otherwise, so a boot that hangs is still cut. This comes from reading the plugin's source and is covered by unit
tests of the limit (`tests/test_local_resume.py`); which of the two boots takes the lock first was not observed on a
live host. If both fail anyway, `pi-omnigent repair` and, for a half-built folder, section 27 lead out.

**What the service does with a boot that failed.** The plugin puts the reason in more than one place: the
resumption's error, the initialization's `phase`, `error` and `issues` (a code in parentheses inside one of its
sentences counts, as in "(reason: wrong-core-distribution-version-or-path)"), and the top-level `error`. 0.2.18 looked
at the resumption's reason and error code and the top-level error code only, so a boot that was busy or whose
installation failed ended as "needs attention" after the first try on a remote server. Now the service reads every
place. Against a remote server it retries every 60 seconds, as long as its 780 seconds last, what clears up by itself:
a server that is not reachable, `OPERATION_BUSY` and `LOCK_UNAVAILABLE`, an installation that did not finish
(`DEPENDENCIES_MISSING`, `OMNIGENT_UPGRADE_PENDING`, a failed download) and an initialization that failed and names no
reason. It stops at once for what a later boot does not change, printing `Omnigent recovery: needs-attention`
(`MAINTENANCE_PRESERVATION_REQUIRED`, `HOST_NAME_COLLISION`, `DATA_DIR_UNSAFE`) or `authorization-needs-setup` (a login
is needed). The cases in `tests/test_local_resume.py` are the plugin's answers as its code produces them (captured in a
scratch folder from its `boot()` on 2026-12-18); no live host and no server were involved, and the 780 seconds are
checked as a number, not by waiting for them.

**`pi-agent doctor`** is the check that it worked. It only reads, and it never opens `tool_relay.json`, which holds a
bearer token (it looks at the file's kind, mode, size and time, and from `mcp_startup.json` it takes the status of
the server named `omnigent` and a count, not the error text). It reports PASS, WARN, FAIL or NOTE for:

- the host of this install (found by its `OMNIGENT_CONFIG_HOME`, read from `/proc`; a Mac has none, so there it
  checks the folder `$PI_AGENT_HOME/home/.omnigent` and says so) has `OMNIGENT_DATA_DIR` set to an absolute path,
  and that path is a real directory of this user, not a link; each of `codex-native`, `pi-native` and
  `antigravity-native` below it likewise;
- the host started after the Omnigent that is installed now (the one restart, above);
- the Omnigent patches of this kit (`docs/OMNIGENT-PATCHES.md`) are in place, asked of the patch step itself with
  `--check`, which writes nothing (a WARN names each one that is not), and the host started after a patch last wrote a
  file of that Omnigent. Pi Web writes a patch that the host loads only at a start at which nothing runs from that
  Omnigent, so a restart does not always bring it: the MCP bridge of a native terminal (Claude Code, for one) outlives
  the restart in a `tmux-spawn-*.scope` of its own while its conversation is open, the same process that can keep the
  replacement of Omnigent pending ("The one restart", above). Pi Web's log then says "NOT applied now" with the pids;
  close those conversations and restart again. (With kit 0.2.19 on Linux, the connection service could also start the
  host before Pi Web came to the patches; from 0.2.20 on, `pi-web.service` runs the patch step as its `ExecStartPre=`,
  and the connection service waits for it: `docs/OMNIGENT-PATCHES.md`, "A running host".) Kit 0.2.19 had no such check, and its
  notes said that a fix of the patches reaches a host at its next restart;
- for the newest open conversation of each engine, judged by the runner pid in its `owner.pid`: `tool_relay.json`
  is there as a regular owner-only file, and for Codex `mcp_startup.json` says that the MCP server `omnigent` is
  `ready`. A conversation that has ended has no `tool_relay.json`, because the runner removes it when a conversation
  ends (a NOTE); an open one older than a minute without it is the failure of the second limit above. With no
  conversation yet it says so: open one in each engine and run it again while it is open. Only folders named the
  way Omnigent names a conversation folder (32 hex digits) are looked at, so its own entries (`.locks`, and in
  `codex-native` also `process-owners` and `process-registry.json`) are not. A folder without `owner.pid` is never
  taken to be open: Omnigent writes that file in the step that makes the folder, so such a folder is what is left of
  a conversation that ended (agy can make part of its folder again after the runner removed it), and it gets a
  NOTE. Kit 0.2.19 took both kinds for open conversations and reported failures that were not real; 0.2.20 fixes it.
  Such a folder is looked at only when no folder of that engine since the host started has an `owner.pid`, so a
  newer one does not hide the last real conversation (a NOTE counts the newer ones that were passed over); an
  `owner.pid` that holds no pid, is empty or cannot be read is treated the same way and the NOTE says which (Omnigent
  keeps such a folder and never removes it). Omnigent 0.23.0 writes `owner.pid` again at every turn, in place, which
  does not change the time of the folder: its time counts as activity, so a conversation resumed since the host
  started is judged and not passed over as older than the host.

Exit status 0 is ok, with warnings or with nothing to judge yet, 1 is a failure, 2 a mistake in the command. `--json`
gives the same as one document (`pi-agent-doctor/v1`), `--data-dir DIR` names the folder to look in, `--no-host` skips
the process lookup. `--recent MINUTES` of kit 0.2.19 is still accepted, so that a command line written for it runs,
and is ignored, with a NOTE. `tests/pi-agent-doctor.test.mjs` plants a token, an error text, an environment variable and a
command-line argument and fails when any of them reaches the output. `PI_AGENT_DOCTOR_PROC_ROOT=DIR` is for those
tests only: the host is then looked for below `DIR` instead of `/proc` (a `DIR` that does not exist is a Mac), which
is how the Mac branch is tested on Linux, and the output says in a NOTE that the setting is on. Nothing sets it in an
installation.

**What a server has to offer, and what follows it.** A host that has been restarted runs Omnigent 0.23.0. Changing
the model of an Antigravity conversation from the web page needs two things of the server that this kit does not
supply: that it forwards the change to the host (a server on 0.23.0 does) and that its page offers a model list for
Antigravity, which the page that comes with Omnigent does not have (0.23.0 and 0.26.0, read in the packages). A server
whose page has one has added it itself, and it moves with that server and not with this kit. A server that moves to a
newer release (0.26.0 is out) is followed by the hosts in one change: pin, lock and plugin together, which
`tests/omnigent-pin-consistency.sh` guards. Every patch of the kit is gated on the releases it was read against and
reports and skips any other one, so on a release that was not read, a feature of the kit is missing and nothing else
fails.

**Disk.** A new installation needs about 6 GB free (5769 MiB with Antigravity, 5136 MiB without) and an update over
0.2.18 about 3.9 GiB (4033 MiB with Pi Web built from source, 3933 MiB with a prebuilt one); `install.sh` checks
first, before it changes anything, and says how much is missing (`PI_AGENT_MIN_FREE_MB` asks for another amount, 0
skips the check; the sizes are in `lib/common.sh`, estimated from sizes measured on Linux x86-64). It used to find out
half way: on a full disk 0.2.18 left the plugin's own install of Omnigent failing with "Omnigent dependency
installation failed. Check container network access, uv, and registry access". The plugin's message now goes on, when
less than 2 GiB is free where it installs, with "The disk may be full: N MiB are free where the plugin keeps its
Omnigent, and installing it takes about 1.2 GB" (an edit of the kit's `omnigent-plugin-model-options-hook-patch.mjs`).

An update asks for more than its steps write, because of the plugin. The plugin replaces its Omnigent only when the old
copy, a new one and 1 GiB are free at the moment it starts (`replacementDisk` and `UPGRADE_MIN_FREE_BYTES` in its
`src/upgrade.mjs`: 565 + 600 + 1024 = 2189 MiB for the environment of 0.16.0, plus the size of the copy that an earlier
replacement still keeps: `keptBytes`, see "The way back to 0.2.18"), and that is after every step of the installation
has written what stays. The check adds up the steps, then that room as a row of its own, then the
replacement (a new environment of about 580 MiB while the old one of 565 MiB is still there, and the 325 MiB of wheels
that a 0.16.0 host lacks) and a margin of 256 MiB: 1588 MiB for the steps before the plugin, 2189 for the plugin and 256,
4033 MiB. Two earlier plans were too low. Before the plugin's gate was counted at all, a disk with 2059 to 2321 MiB free
passed, the installation said "done", and Omnigent stayed on 0.16.0 with the replacement deferred
(`OMNIGENT_UPGRADE_PENDING`, low disk). The plan of the first candidate counted only the plugin's 1 GiB floor (2868 MiB);
the plugin that is bundled now also wants the old copy and a new one beside it, so that a disk with 2868 to about 3776
MiB free would have passed and been deferred again. The plan keeps the old environment on disk while the new one is
written, which is the order the plugin uses (it renames the old one aside, and since the plugin of this release keeps it
as the way back once the new one has passed its guard, so that both environments stay on the disk afterwards: the
replacement row of the plan counts the old one as staying, 580 MiB more, and 325 MiB of wheels while the cache is cold);
the plugin's rule counts the old copy as if it needed free space, which it does not before the replacement, so the figure
is a little higher than the replacement itself needs, and it is the figure that decides whether the plugin starts. A
copy that an earlier replacement still keeps is measured by the plan (`pa_plugin_kept_mib` in `lib/common.sh`: `du` of
`data/omnigent-plugin/uv/tools/omnigent.previous`, 600 MiB when it cannot be measured, 0 when there is none) and added to
the room row as the plugin's rule does, and the replacement row then counts it as already on the disk
(`tests/disk-preflight.sh`, the block on the kept copy; `tests/omnigent-pin-consistency.sh` compares the sum with the
plugin's source and the folder name with the plugin's). The sizes
are the constants `PA_PLUGIN_*` and `PA_WHEELS_MIB` in `lib/common.sh`, with the measurements next to them (a 0.16.0
environment of a live host: 565 MiB; environments built in a scratch folder by the plugin: 526 MiB for 0.16.0 and 537
MiB for 0.23.0 without the lock, 579 MiB for a 0.23.0 test bed; 32 of the lock's pins, 324 MiB unpacked and about 132
MB to download, were missing from the plugin's environment of that host). `tests/disk-preflight.sh` section J checks
the band (2059 and 2321 MiB are refused, so are 3776 and anything below the exact need, the exact need passes).

*The wheel cache.* The omnigent stage used to keep its own uv cache, `tmp/uv-cache` (446 MiB, never emptied, with its
venv's files as second names of the cache's), next to the plugin's `data/omnigent-plugin/uv-cache`, which holds the same
wheels. It now installs from the plugin's cache, so a wheel is fetched once (about 160 MB for the whole lock, 16 MB for
the four pins that 0.2.19 changed) and kept once, and it removes `tmp/uv-cache` after a stage that worked (a link is left
alone). It installs with `UV_LINK_MODE=copy` (`clone` on a Mac) so that no file of its venv is a second name of a file
in a cache that the plugin installs from: a patch of such a file would rewrite the cache's copy, and the plugin's guard
refuses a file with a second name (`unsafe-source-file`, sections 22 and 27). Measured on 2026-12-18 with the pinned uv and the real PyPI, in a scratch
folder: the stage took 11 seconds, left a venv of 455 MiB, a cache of 475 MiB and 104 MiB of Python (the plan says
1050 MiB for the three), no file with a second name, and a second run wrote nothing. Two uv processes on one cold cache
at the same time (the stage and a plugin install), tried with a local index and the pinned uv, each fetched every wheel
once and both installs were complete. Pruning was not an answer: `uv cache prune` reports nothing unused, and
`uv cache prune --ci` removes every unpacked wheel, which is deleting the cache. What the plugin's replacement still
needs from the network is one resolution of metadata (small files, no wheels): the stage's `uv pip sync` does not
leave the metadata that `uv tool install --offline` wants, so an offline replacement from the stage's downloads alone fails
(tried with the pinned uv and a local index). On a host that runs tight, `data/omnigent-plugin/uv-cache` (about 0.5 GB) can
be removed when nothing installs; the next replacement or repair fetches again.

**Dependencies, and which installs check hashes.** The plugin's Omnigent is installed against the kit's lock on every
platform now (on an Intel Mac only before): `pi-agent-env.sh` sets `PI_OMNIGENT_UV_CONSTRAINTS` to
`$PI_AGENT_HOME/omnigent/requirements.lock` when that file exists, and the plugin's installer is patched at fetch and
wire time to pass it as `--constraints` (the same edit as the darwin patch's, kept in both so that the order of the
patches does not matter). The lock moved from 0.16.0 to 0.23.0 by four pins: `omnigent`, `omnigent-client`,
`omnigent-ui-sdk` and `certifi`. To install without it, start Pi Web with `PI_OMNIGENT_UV_CONSTRAINTS=` set to
nothing. That fixes the versions. It does not by itself make uv check a hash, and the release notes of the first
candidate said it did. What checks hashes, exactly:

- *Verified:* the kit's own venv, the omnigent stage of `install.sh` (`uv pip sync --require-hashes
  vendor/omnigent-requirements.lock`, every platform); and the download that the plugin does ahead of a
  *replacement* of the Omnigent it manages: `uv pip install --require-hashes --requirement <the lock>` into its cache
  (it does this when the lock has hashes and pins the release it installs; with a constraints file without hashes it
  uses `--constraints` and nothing is verified; the replacement then installs offline from that cache, and that
  install does not check hashes again, it uses what was downloaded and checked).
- *Not verified:* the plugin's *first* install of an Omnigent (no managed copy yet: `uv tool install omnigent==0.23.0
  --constraints <lock>`: versions pinned, hashes not checked, because `uv tool install` has no `--require-hashes`,
  tried with uv 0.12.10), and every install by a plugin that was not given the lock.

*What the lock changes on a host that resolved freshly.* Until 0.2.18 the plugin's own Omnigent on Linux and on Apple
silicon was resolved without constraints: the newest release of every dependency on the day it was installed, which
the lock's "the releases the hosts have run until now" did not describe (the kit's own venv had run those, and Intel
Macs had been constrained since 0.2.5). Measured read-only on 2026-12-18 against the plugin's Omnigent 0.16.0 on a live
Linux host (94 distributions, installed 2026-11-23): 64 are at the release the lock names, 26 are older in the lock and
4 newer (`omnigent`, `omnigent-client`, `omnigent-ui-sdk`, `certifi`, the four that 0.2.19 changes on purpose).
The larger steps down: `claude-agent-sdk` 0.2.176 to 0.2.163, `fastapi` 0.162.0 to 0.142.2, `starlette` 1.10.0 to
1.7.0, `pydantic` 2.14.2 to 2.13.5 (`pydantic-core` 2.50.2 to 2.46.5), `sqlalchemy` 2.1.6 to 2.1.1, `anyio` 4.16.0 to
4.15.1, `jiter` 0.18.0 to 0.17.0, `json5` 0.17.3 to 0.15.0, `filelock` 4.2.6 to 4.0.8; `cryptography` and
`argon2-cffi-bindings` stay. A host that resolved on another day differs in other pins (a fresh resolution on the day of
the rehearsals, 2026-12-18, differed from the lock in 47 of the 94). So the move to 0.23.0 is also a move to the
dependency releases that the lock was made from, for a host in that situation, and the replacement installs them
even though some are older than what the host had.

**Folders of conversations: what removes them.** The folders that a host keeps for Codex, Pi and Antigravity
conversations (what Codex needs to continue them, Pi's session file, Antigravity's conversation database, the token and
tool-relay file of the bridge) and the caches of the files that were attached are removed by two things in Omnigent,
and the plugin of this release stops only the first:

- *The idle sweep of a 0.23.0 host* (`prune_orphaned_dirs`) removes the folders of conversations that have been idle for
  7 days. The plugin keeps every such folder that holds anything, as the plugin of 0.2.18 did for 0.16.0 (plugin side:
  `docs/maintenance-preservation.md` in its repository).
- *The runner's teardown of a conversation* (`_delete_native_bridge_dirs`, in `omnigent/runner/native/orchestration.py`)
  is not covered by the plugin. It removes the bridge folders of all eleven native engines for that conversation and the
  upload caches, with no check that the process that owns the folder is gone and none that the folder holds anything.
  A 0.23.0 server asks the runner for it when a conversation is archived (after the 8 seconds in which Undo works), when an
  agent closes a conversation with `sys_session_close` (which archives it), when a side chat or sub-agent that runs on its
  parent's runner is stopped, when a fork that could not be created is released, and when a conversation is deleted. Nothing
  calls the runner's `DELETE .../resources` by itself (searched in the server's code). The request reaches the runner only
  while the runner is connected to the server.

So under a 0.23.0 server, archiving a Codex, Pi or Antigravity conversation removes what its host needs to continue it:
the server keeps the transcript, the host's folder is gone. Whether a conversation that was unarchived can be continued
was not tried. Pi can rebuild its session file from the items that the server keeps (`harnesses/pi_native/resume.py`),
Codex partly (read in its code, not tried), and nothing in Omnigent restores the conversation database of Antigravity.
This is not new in 0.2.19. The runner of 0.16.0 has the same function, so a host that has not been upgraded is asked to
do it too by a server that already runs 0.23.0; a 0.16.0 server did not ask on archive, only when a conversation was
deleted. The plugin's `docs/maintenance-preservation.md` says "the protection is maintenance-only",
which is right and is the whole of what it protects. If you may want to continue a conversation, do not archive it.

*Disk growth, for hosts that run tight.* Because the plugin keeps every folder that holds anything, the idle sweep never
reclaims the folders of conversations that were abandoned without being archived, and nothing else does: they grow
without bound, and so does the secret material in them (the bridge token, `tool_relay.json`), which Omnigent's own sweep
would have deleted. The runner's teardown above is the only thing that reclaims them. One long-running host (0.16.0,
Linux), measured on 2026-12-18 with `du`: 62 Codex folders of 6.4 GB in all (median 23 MiB, 90th percentile 220 MiB, the
largest 983 MiB, of which 683 MiB Codex's `sessions`), 236 MiB of attachments and 691 MiB of logs. The installer's disk
check does not count this growth. To see where the space is, `du -sm "$PI_AGENT_HOME"/home/.omnigent/*-native/* | sort
-rn | head` only reads. Archive or delete in the web page the conversations you are finished with, so that the runner
removes their folders. Do not remove a folder by hand while a process runs from it (`owner.pid` names the runner's
process), and remember that removing it has the same effect as the archive above.

**The way back to 0.2.18.** Nothing in 0.2.19 undoes the move to Omnigent 0.23.0 by itself, and installing 0.2.18 over it does not.
The plugin of 0.2.18 (0.3.44) has no logic for a managed Omnigent of another release: it installs one only when it
finds none, and its maintenance guard accepts 0.16.0 only. Over the 0.23.0 that 0.2.19 left, it answers
`MAINTENANCE_PRESERVATION_REQUIRED` with "Omnigent maintenance preservation could not be verified (reason:
wrong-core-distribution-version-or-path)", the host does not start, and nothing repairs it by itself. Do one host at
a time: every conversation that is running on the host ends at the first stop. Two routes follow, for Linux, and then
what a Mac needs on top of them. The second route needs nothing from the plugin of 0.2.19 and is the one that was run, in pieces (below).
Of the first, the part that belongs to this release was run, with the real plugin and uv in a scratch folder: the
replacement that keeps the copy, and `pi-omnigent repair --rollback` with its refusals ("What was run", below).
The installer of 0.2.18 was run over neither. The first route is shorter and depends on a copy that the plugin
keeps only until a host has connected from the new Omnigent.

*The kept copy, and `pi-omnigent repair --rollback`.* After a replacement that it accepted, the plugin keeps the
Omnigent that it replaced: the folder `data/omnigent-plugin/uv/tools/omnigent.previous` (a rename, no copy) with a
record of what it was (`replace/previous.json`), about 565 MiB. It keeps it until a host that **the plugin started** has
connected from the new copy (at the connect and at the resume from the receipts; a host that a supervisor runs is not
started from this folder and does not count), for 7 days at the most (looked at at every start), or until the next
replacement is accepted. **For an ordinary Linux install of this kit that is a short time:** the plugin resumes the
host in the boot that replaced Omnigent, so the copy is released as soon as that host is online again from 0.23.0
(the connect was run against a real server on the loopback interface; the resume from the receipts is read in the
plugin's source and covered by its own tests, and was not run here). It is still there when the host does not come up from the new copy (the error then ends with "pi-omnigent repair
--rollback puts it back"), when the boot could not reach the server, or when Pi Web is stopped before the host has
connected; once a host has connected from the new copy, Route 2 below is the way. `pi-omnigent status` has
`previousOmnigent` (`version`, `replacedBy`, `since`, `until`, `command`) while a copy is kept, and `pi-omnigent
doctor` shows it on its `omnigent` line as information, not as a warning.

`pi-omnigent repair --rollback` takes no other argument. It refuses with `ROLLBACK_UNAVAILABLE` when nothing is kept, and
with `OMNIGENT_UPGRADE_PENDING` (reason `replacing`) when a replacement is running or was interrupted (`pi-omnigent repair`, or
the next start, finishes that); before it stops anything it makes
the two checks of `repair --update` (something besides the plugin's own host would keep the copy in use; it is typed inside
a conversation of that host), so a refusal stops nothing. Then it stops the plugin's own host if one runs, waits for what
the host left behind, swaps the two folders with the journal of a replacement (an interruption is finished by the next
start), checks the copy that is back with the plugin's guard, and starts the host again from its receipts if it had
stopped one (with Pi Web stopped, as in Route 1 below, there is none). Nothing is kept after a rollback: the newer
copy is deleted. The newer release is **on hold** (`rollback-requested`): a start of Pi Web does not install it again,
`pi-omnigent repair --update` does. **The request that holds it back is written before the first copy moves**
(`replace/attempt.json`, reason `rollback-requested`, from the release that is kept to the pin), and every refusal or failure
that changed nothing takes it back and puts back the record that was there. A process that dies in between leaves either the
copy that was live, with a request that nothing followed (the first start that finds the live copy at the pin clears it), or the
older release with the request (the next start leaves it alone); it does not leave an older release that the next start
replaces again as if nobody had asked, which the plugin of source commit d23a1eb could do when the process died after the swap
and before the record was written (its successor's changelog says so; that was not run against d23a1eb here). A way back that was interrupted and is undone by the next start gives the kept copy back its own
record (which release it is, which release replaced it, and its own 7 days). If something still runs from the new copy, or the swap fails, the host is started
again from the new copy and the kept one stays (`in-use`, `back-failed`). If the guard refuses the copy that is back,
the host stays stopped and the answer says so. A rollback does not undo what the newer Omnigent did to its own data:
conversations that a 0.23.0 host started stay as they are. A copy that was never kept (an installation whose
replacement was done by a plugin before this one, or a kept copy older than 7 days) cannot be gone back to. A copy is let go
by the next replacement to another release that the plugin accepts. An explicit `repair --update` on an install that is
already on 0.23.0 reinstalls 0.23.0 and leaves the kept copy, its record and its 7 days as they were: the copy that the
reinstall replaced is the same release, no way back to anything, and is deleted (the plugin of source commit d23a1eb kept it
in the place of the way back, so that the way back to 0.16.0 was gone). When the plugin accepts a new copy and cannot keep
the old one (the rename to `omnigent.previous` or the record fails), the new copy stays and the result says so, with a warning
that the old copy still waits beside the tool folder and a `keep` step that failed; the old copy waits as `omnigent.aside`
with its journal, `pi-omnigent status` shows the replacement as unfinished (`replacing`), and until the next start or
`pi-omnigent repair` has finished it, `repair --rollback` answers that a replacement is not finished (it used to say that
there is nothing to go back to) and an explicit `--update` is refused with `copy-waiting` before anything is downloaded;
neither changes anything.

Until the replacement has been accepted, the old copy is the folder `data/omnigent-plugin/uv/tools/omnigent.aside`, and
a failed or killed replacement puts it back by itself. `tests/upgrade-rehearsal.sh` shows the kept copy after a
replacement (scenarios A and B), runs `--rollback` killed at each of its changes (R1), a copy that cannot be kept (R2) and an
explicit `--update` on an install that is on 0.23.0 already (R3); the connect of a host that lets the kept copy go was run by
hand, and the script's header only describes it (`docs/TESTING.md`, "Integration of review round 3 of 0.2.19" and "Integration
of review round 4 of 0.2.19").

**Route 1, with the kept copy (Linux).** Use it while the plugin still has the copy: `pi-omnigent status` shows
`previousOmnigent`, or the folder `data/omnigent-plugin/uv/tools/omnigent.previous` exists.

1. `pi-agent stop`, in a terminal on that machine. Pi Web and the host stop together.
2. `pi-omnigent repair --rollback`, and check with `pi-omnigent status` that it says Omnigent 0.16.0. The newer release
   is on hold, so a start of Pi Web would not install it again; Pi Web can stay stopped, because the next step puts the
   plugin of 0.2.18 back and starts Pi Web.
3. Install 0.2.18 as you installed this release. Its omnigent stage rebuilds the kit's own venv with 0.16.0 from the lock
   of 0.2.18 (`uv venv --clear`, then `uv pip sync`; about 160 MB to download and 480 MiB on disk, because 0.2.19
   removed the stage's old wheel cache), its fetch stage puts the plugin of 0.2.18 back, and its service step starts
   Pi Web again.
4. `pi-omnigent status`.

**Route 2, without it (Linux).** This is the route that was run, in pieces (below).

1. `pi-agent stop`, in a terminal on that machine. Pi Web and the host stop together.
2. Install 0.2.18 as you installed this release. Its omnigent stage rebuilds the venv with 0.16.0 from the lock of
   0.2.18 (`uv venv --clear`, then `uv pip sync`); 0.2.19 removed the stage's old wheel cache, so that is a download of
   about 160 MB and about 480 MiB on disk. Its service step starts Pi Web again, and the plugin then refuses the 0.23.0
   folder: expected.
3. `pi-agent stop` again.
4. Put the Omnigent of 0.16.0 back with the plugin's own command, `pi-omnigent install-dependencies --update`. It runs
   `uv tool install --force omnigent==0.16.0` over the managed folder and then the guard. A good answer has `"ok": true`
   and `"changed": true`, and `"coreVersion": "0.16.0"` under `maintenancePreservation`. Plugin 0.3.44 applies the
   lock only on an Intel Mac, so on Linux uv chooses the newest dependencies of that day, as a new 0.2.18 installation
   did. Run it by hand and wait for it, and do not leave an installation to the plugin's boot (it would also install
   when the folder is missing, see below): 0.2.18's resume service gives a boot 180 seconds, and a boot cut off in the
   middle is the failure of section 27.
5. `pi-agent start`, then `pi-omnigent status`.

An alternative to step 4 is to take `data/omnigent-plugin/uv/tools/omnigent` **and its two links
`data/omnigent-plugin/bin/omnigent` and `.../omni`** out of the way (rename them, outside `uv/tools`) and run
`pi-omnigent install-dependencies`, which then installs 0.16.0 fresh. Moving the folder alone does not work: the two
links dangle, uv stops with "Executable already exists: omni", and the plugin reports "Omnigent dependency installation
failed. Check container network access, uv, and registry access", which is not what happened. Keep the renamed copy
until Omnigent works again, and delete it afterwards: it is about 540 MiB, and it is a virtual environment that only
works at the path it was made at, so restoring a copy that you kept before the upgrade means moving it back to
exactly that path (that was not tried).

**On a Mac,** both routes need the host stopped by hand wherever a step says `pi-agent stop`: the host outlives Pi Web
there (section 21), and the plugin of 0.2.18 (0.3.44) cannot stop it, because it finds its host through `/proc`
(section 6); the plugin of this release stops a host only when its receipt has a start time, which a host that the plugin
of 0.2.18 started does not have (section 28, "The one restart"). So after `pi-agent stop`, do steps 2 and 3 of the Mac route under **The one restart**, above (the
`host stop` command of section 5, then the `ps` check that nothing runs from `data/omnigent-plugin/uv/tools/omnigent`),
and only then go on.
Installing 0.2.18 on a Mac is the way that Mac was installed (the installer package or `install.sh`). **No way back has
been run on a Mac**, and the plugin's own notes say that nothing it does to a host there was exercised except against
the `ps` of a Linux machine and test doubles.

What was run, on 2026-12-18, in a scratch folder with the pinned uv 0.12.10 and the real PyPI, and no kit installer, no
Pi Web, no server: plugin 0.3.45 installed Omnigent 0.23.0 (18 seconds, guard `applied`); plugin 0.3.44 refused it
(`MAINTENANCE_PRESERVATION_REQUIRED`, `wrong-core-distribution-version-or-path`, nothing changed); step 4 of route 2
replaced it with 0.16.0 (9 seconds, 72 MiB more in the cache, guard `applied`); the alternative with the folder moved but
the links left failed as described; with the links moved too it installed 0.16.0 in 4 seconds and a second run changed
nothing. The times and sizes come from a fast connection and a cache that already held most wheels, and are not a
prediction.
Not run in that run: the installer of 0.2.18 over an installation of 0.2.19, a host that is connected to a server, Pi
Web, a Mac (the Mac steps above are reasoned from the plugin's source and from sections 5, 6 and 21, not run), route 1
(the kept copy and `pi-omnigent repair --rollback`), and putting back a copy that you kept yourself.

The kept copy and `--rollback` were run later, with the plugin of source commit d23a1eb, against the real uv and PyPI in
scratch folders (`docs/TESTING.md`, "Integration of review round 3 of 0.2.19"): after a replacement the old copy is kept, file
for file as the old environment was (7,993 entries), with its record and the `previousOmnigent` of `pi-omnigent status`;
`--rollback` refuses while a process runs from the new copy and changes nothing, and otherwise puts back a working 0.16.0
(it imports, the guard passes, the launcher reports it) in about 4 seconds, holds the newer release (a plain
`install-dependencies` leaves 0.16.0 alone, `--update` installs 0.23.0 again and keeps the old copy again), and a second
`--rollback` answers `ROLLBACK_UNAVAILABLE`; a plugin host that connected from the new copy to a real Omnigent 0.23.0
server on the loopback interface released the kept copy (`--rollback` then answers `ROLLBACK_UNAVAILABLE`), and when
the connect failed (nothing listened) the copy stayed and the error said that `pi-omnigent repair --rollback` puts it
back; a copy kept for more than 7 days is let go at the next start (the record was edited to say 8 days). The same runs, with the
plugin of source commit d23a1eb, showed that any later accepted replacement lets the kept copy go, and that included
`pi-omnigent repair --update` (or `install-dependencies --update`) on an install that is already on 0.23.0: it reinstalled
0.23.0 (a whole replacement, `"changed": true`, no `upgrade` in the answer), kept *that* copy, and the way back to 0.16.0 was
gone. The plugin that 0.2.19 bundled (source commit bf82010) does not, and neither does 0.3.46-antigravity.0 of 0.2.20, the same code: the same command reinstalls 0.23.0, deletes the
copy that it replaced and leaves the kept 0.16.0 copy, its record and its window as they were (scenario R3 of
`tests/upgrade-rehearsal.sh`, "Integration of review round 4 of 0.2.19" in `docs/TESTING.md`, where `--rollback` killed at each of
its changes and a copy that cannot be kept were run as well, scenarios R1 and R2). The release of the kept copy by the connect of a
host was run with d23a1eb only. Still not run: a copy kept by hand, a host
that the plugin of 0.2.18 started and that the new plugin then replaced (the host of these runs started from the new
copy), the resume of a host from its receipts, a server of yours, Pi Web and a Mac.

What a 0.16.0 host does with what a 0.23.0 host wrote could not be tested: no server was run. Read in the two packages
(and the plugins): the folders of the three engines have the same root and names. 0.16.0 builds them under
`~/.omnigent`, which in this kit is `$PI_AGENT_HOME/home/.omnigent`, and 0.23.0 builds them under `OMNIGENT_DATA_DIR`,
which both plugin versions set to that same folder. 0.23.0 adds files that 0.16.0 never reads (`routing_key`,
`session-env/`, `mcp-auth-status.json`, some for OpenCode) and writes `mcp_servers.omnigent.env.OMNIGENT_DATA_DIR` and a
tool timeout into the Codex configuration of a conversation. The token store has the same three fields per server
(`token`, `user_id`, `expires_at`), and `config.yaml` is read by 0.16.0 as a plain mapping. Neither release writes a
version marker into these files, so nothing refuses and nothing migrates. There is no database of Omnigent's own within
three levels of the folder of the live host (the SQLite files deeper down are Codex's); the host package of both
releases mentions SQLite only in its local-server mode, and what the plugin's host does with it was not checked. Plugin
0.3.44 reads its `state.json` as a free-form object, so keys that 0.3.45 wrote do no harm. Not established: the fields of
the per-conversation files (`bridge.json`, `state.json`, `owner.pid`, `tool_relay.json`) and of `config.yaml` entries
that 0.23.0 wrote were not compared one by one, and whether a 0.16.0 host continues a conversation whose folder a 0.23.0
host wrote was not run. What does not change is the server: one that already runs 0.23.0 serves a 0.16.0 host until that host is
upgraded.

**Written and checked by AI.** The changes of 0.2.19 were written by AI agents and checked by AI agents; no person has
read them. What was run is in `docs/TESTING.md`.

## 29. 631 MB of speech models stay after the upgrade: `pi-agent prune-speech-models`

Agent Connect 0.1.31-antigravity.0 and earlier (native 0.2.22 and earlier)
ran Paseo 0.18.1 with voice dictation on, Paseo's default, and its first
start downloaded the local speech model into
`$PI_AGENT_HOME/data/pi-paseo/daemon/models/local-speech` (631 MB in a test
install of 0.2.22: the `.tar.bz2` under `.downloads/` and, where `bzip2` was
there, the unpacked model). Since 0.2.23 Agent Connect writes
`features.dictation.enabled: false` when the owner set no value, so nothing
reads that folder any more, but no release removes it: a removal that nobody
asked for could take a model that somebody still uses (dictation turned on
again, a value in the daemon's environment).

**What to do.** Run `pi-agent prune-speech-models --dry-run` to see the
folder and its size, then `pi-agent prune-speech-models` and type `yes`
(`--yes` for a script). `pi-agent doctor` gives a NOTE with the size when
the folder is there and dictation is off.

**What it decides from.** What Paseo 0.18.1 reads, in its order:
`PASEO_DICTATION_ENABLED` in the environment of the command (a native
install's daemon gets none from the kit; set it the same way in your shell
if you set it for the daemon), then `features.dictation.enabled` of
`data/pi-paseo/daemon/config.json`. Only Paseo's own off words (`false`,
`0`, `no`, `n`, `off`) count as off; no value, or no `config.json` yet,
means on (Paseo's default), and the command refuses. An explicit
`PASEO_VOICE_MODE_ENABLED` or `features.voiceMode.enabled` that turns voice
mode on refuses as well (voice mode uses the same models).

**What it touches.** That one folder and what is in it. Not `models/`
itself, not `config.json`, the server identity, the pairing or the log, and
not a folder that `PASEO_LOCAL_MODELS_DIR` or `providers.local.modelsDir`
names. Each of `pi-paseo`, `daemon`, `models` and `local-speech` must be a
real folder of the user (a link anywhere on the way refuses); everything
inside must belong to the user and be on the same file system; a link inside
is removed as a link and its target is left alone. It looks again right
before it removes, and changes nothing when the folder or the setting moved
in between.

**Turning dictation on again later** downloads the model again (about
630 MB) at the next start of Agent Connect.

## 30. Pi Web 0.25.0 (native 0.2.25): what changes on an installed machine

**Upgrade.** `./install.sh` from the 0.2.25 checkout with the 0.2.25 Pi Web artifact replaces the Pi Web tree
(0.10.0 -> 0.25.0, Next 16.5.1, Pi SDK 1.11.0), the Omnigent plugin (0.3.50-antigravity.0) and Agent Connect
(0.1.33-antigravity.0). The plugin source of both is unchanged apart from the Pi Web version they name, and Agent
Connect's runtime revision stays `0.18.1-r1-650ff47586d4`, so the Paseo daemon is not asked to restart. Pi Web
itself has to be restarted once to serve the new tree (`pi-agent restart`, or `systemctl --user restart
pi-web.service`, from a terminal on that machine, not from a conversation running on it: the restart ends the
conversations that are running, and on a Mac the Omnigent host can outlive it, as before, see section 21).

**`pi-web update` is refused.** Pi Web 0.25.0 has `pi-web update`, which installs the newest `@agegr/pi-web` from
npm. In this installation that would be an unpatched Pi Web without the Omnigent, Agent Connect and AI 帳號 tabs;
upstream refuses a tree that is not a global npm install, but then tells the user to run
`npm install -g @agegr/pi-web@latest`. The `pi-web` wrapper that `install.sh` writes (stage `wire`) refuses
`update` itself (exit 1, `pi-web update is turned off in Pi Agent: ...`, the way to update Pi Agent instead) and
hands every other command (`status`, `stop`, `open`, `version`, a bare start) to Pi Web unchanged. Pi Web's own
"a newer version is available" notice is turned off as well: `pi-agent-env.sh` sets
`PI_WEB_SKIP_VERSION_CHECK=1` (an explicit value wins), next to `PI_SKIP_VERSION_CHECK=1` for the Pi CLI. The
`piweb` stage no longer makes the link `$PI_AGENT_HOME/piweb/bin/pi-web` to upstream's `pi-web.js` (up to 0.2.24 it
did; nothing used it, and it was a way around the wrapper that would show upstream's npm advice).

**New files in the data folder** (`$PI_AGENT_HOME/data`, which is `PI_CODING_AGENT_DIR`):
- `pi-web-run/`: one small JSON record per running Pi Web server (its pid, port and URL), read by
  `pi-web status`, `pi-web stop` and `pi-web open`. A server removes its record when it exits; a record whose
  process is gone (a server that was killed, `pi-agent stop` on a machine without systemd, which uses `pkill`) is
  removed the next time one of those commands lists them. Nothing in the kit reads or copies it; the installer and
  the way back leave it alone, and it can be deleted while no Pi Web runs.
- `pi-web-session-state.json`: pinned and archived conversations and the order of projects in the sidebar.
- Pi Web 0.25.0 and Pi SDK 1.11 also rewrite files that were there before: some keys of the Pi `settings.json`
  (`steeringMode`, `followUpMode`, `httpProxy`, and `notices.*`, which replace `showCacheMissNotices`), and, on load,
  the saved image models of `models-store.json` (`openrouter-images` becomes `openrouter-chat-images`). Keep a copy
  of these two files from before the upgrade if you may go back (below).
- **Tool presets are remembered per project** (upstream #2206): after the upgrade choose the tools once more in
  each project.

The kit has no backup or clean-up rule that walks the data folder (checked for 0.2.25: no script of `install.sh`,
`rootfs/bin` or `rootfs/lib` lists or copies `data/` as a whole), so nothing has to learn about these files.

**Port.** Pi Web 0.25.0 checks the port before it starts and exits 1 with a message when it is taken
(`checkStartPort`); systemd (`Restart=on-failure`) and launchd (`KeepAlive`) keep retrying, as before. Two
programs on 30141 (for example the upstream Pi Web desktop app, which uses the same port) show up as that message
in a restart loop: give one of them another port (`PI_WEB_PORT=...` when installing this one). Since 0.2.26
`pi-web-start.sh` checks the port first and exits 75 with "port N is already used by another program", which the
unit does not restart (`RestartPreventExitStatus=75`; a Mac waits 60 seconds per try), and `pi-agent port N`
changes and keeps the port (docs/DESKTOP-CONTROLS.md).

**Framing.** Pi Web's pages may only be framed by Pi Web's own origin (`frame-ancestors 'self'`, upstream #1827),
unless `PI_WEB_FRAME_ANCESTORS` names more. The Settings › AI 帳號 tab is a same-origin iframe and keeps its own,
stricter policy (docs/AI-ACCOUNTS.md). That policy says `frame-ancestors 'self'` only and does not follow
`PI_WEB_FRAME_ANCESTORS` (the kit does not set it): when another origin frames Pi Web, the tab stays blank (not
tried; open Pi Web in a tab of its own to use it). Up to 0.2.24 there was no framing rule and no such case.

**CJK file names.** Pi SDK 1.11.0 keeps U+3000 and the other Unicode spaces of a path as written (write, edit) and
tries the written path first when reading, the folded one only after it; `rootfs/bin/fix-unicode-space-paths.mjs`
recognises that file, leaves it alone and says `upstream already fixed`, and the `piweb` stage logs `CJK path patch:
the installed Pi SDK already keeps U+3000 ...`. An unknown shape of that file now stops the stage (up to 0.2.24 a
failure of the patcher went unnoticed). `tests/pi-sdk-cjk-paths.mjs` checks the behaviour on the installed SDK.

**Way back to 0.2.24.** Reinstall from the v0.2.24 tag with its own `piweb-0.10.0-*` artifact. Then stop Pi Web
(`pi-agent stop`) and Agent Connect (`pi-paseo stop`), so that nothing writes the two files while they are put back
(the installer starts a stopped Pi Web, so stop it after the reinstall), put back the copies of `data/settings.json`
and `data/models-store.json` from before the upgrade one file at a time, start Pi Web again (`pi-agent start`,
which takes the place of the restart), then start Agent Connect again (`pi-paseo start`, or Settings › Plugins ›
Agent Connect): `pi-paseo stop` records `desiredEnabled: false` first, so Agent Connect stays off until it is started.
Whether Pi SDK 1.4 of 0.2.24 reads the rewritten files without trouble was
not tried; the copies avoid the question. Only those two files go back to their state before the upgrade. Do not
put back a copy of the whole `data/` folder: it also holds the
sessions, logins (`auth.json`), AI 帳號 copies (`ai-accounts/`) and settings saved since the upgrade, which it would
undo. Pi Web 0.10.0 does not read `pi-web-run/` or `pi-web-session-state.json` (they stay, unused). The Omnigent plugin 0.3.49-antigravity.0 and Agent Connect
0.1.32-antigravity.0 of 0.2.24 use the same Omnigent 0.23.0 and Paseo runtime revision, so neither is replaced on the
way back.

## 31. Pi Web 0.26.1 (native 0.2.30): what changes on an installed machine

**Upgrade.** `./install.sh` from the 0.2.30 checkout with the 0.2.30 Pi Web artifact replaces the Pi Web tree (0.25.0
-> 0.26.1, Next 16.5.1, Pi SDK 1.12.0) and the two plugins (Omnigent plugin 0.3.53, Agent Connect 0.1.35, whose
combined adapter is made on 0.26.1; the earlier 0.2.30 drafts carried the kit's own copy). Agent Connect's Paseo runtime
moves to `0.18.1-r1-379bf00e0178` (ws 8.23.4 in the daemon's WebSocket server), so its first start after the upgrade
installs the new runtime in the background (about 0.6-0.7 GB) before the daemon runs. Restart Pi Web once from a terminal on that machine (`pi-agent restart`); the restart ends the
conversations that are running. `pi-web update` stays refused and Pi Web's update notice stays off (section 30).

**Requests from another origin of the same site are refused** (upstream #2328): with Fetch Metadata sent, only
`same-origin` and `none` pass. Opening Pi Web at its own address (`http://127.0.0.1:PORT`, `localhost`, or the tailnet
name with `pi-agent remote on`) is same-origin and works, the Settings › Omnigent, Agent Connect and AI 帳號 pages
included. A page of another port or another host name of the same site that calls Pi Web's API gets 403; the kit has
no such page.

**The terminal follows the app theme** by default (upstream #2375): with a light theme it turns light; the theme button
at the top of the terminal brings dark back.

**Way back to 0.2.29.** Reinstall from the v0.2.29 tag with its own `piweb-0.25.0-*` artifact and restart Pi Web.
Whether Pi SDK 1.12 rewrites `data/settings.json` or `data/models-store.json` was not checked: keep a copy of both
from before the upgrade and, only if Pi Web 0.25.0 then does not read them, put them back one at a time with Pi Web
stopped, as in section 30.
