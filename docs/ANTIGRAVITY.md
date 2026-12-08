# Antigravity CLI on native Pi Agent

Google's `agy` CLI is separate from Gemini CLI and the Antigravity IDE. On a
new macOS, Ubuntu, or Ubuntu-on-WSL2 install, Pi installs the managed CLI by
default when no existing `agy` is detected. Set `PI_AGENT_ANTIGRAVITY=skip`
to skip it for a full install. Existing Pi installs and existing user `agy`
commands are left alone by the default `auto` choice. If a fresh install is
interrupted, its pending choice is retried; `skip` cancels that pending choice.

For an existing Mac or Linux Pi install, explicitly opt in:

```sh
PI_AGENT_ANTIGRAVITY=install ./install.sh
```

That command runs the complete installer, including its normal service stage.
To add only Antigravity to an already prepared installation (scoped Node is
required), use `./install.sh antigravity`. Both commands write the managed CLI
under `$PI_AGENT_HOME/clis/antigravity` and its wrapper under
`$PI_AGENT_HOME/bin/agy`. They do not replace `~/.local/bin/agy`, modify shell
profiles, invoke Google's `agy install`, or copy Google credentials. The Pi
runtime's PATH puts its own bin first; other shells still resolve their existing
`agy` unless the user chooses otherwise. The `skip` choice does not uninstall an
already managed binary. To invoke the managed CLI directly, use
`$PI_AGENT_HOME/bin/agy` (default `~/.local/share/pi-agent/bin/agy`).

`HOME`, cwd and every argument pass unchanged through the wrapper. Sign in
interactively in the HOME that actually runs the session. Google documents a
browser OAuth flow and a manual URL/code flow over SSH. Keychain on macOS or
Secret Service on Linux must be available to that user. WSL2 has its own Linux
HOME and keyring; do not assume a Windows login automatically appears there.
No automatic API-key conversion or automatic approval of Pi tools is done.
Omnigent 0.16.0 itself seeds its isolated session with selected auth files;
this wrapper does not alter that upstream behavior or write credentials.

### Login and session HOME

Pi Web and the Paseo daemon normally run with `HOME=$PI_AGENT_HOME/home`.
When session-home is enabled, Omnigent sessions can instead run with the real
user HOME; that setting does not change the Paseo daemon's HOME. Consequently,
an existing Mac `agy` login, or a login used by an Omnigent session, is not
known to be available automatically to Agent Connect. Installing the managed
CLI or synchronizing Pi resources does not copy or adopt that login. Verify
authentication in the actual Agent Connect provider environment; this candidate
has not demonstrated login sharing there. If authentication is unavailable, a
separate interactive login in the provider's effective HOME may be needed, if
the provider and Google authentication flow support it.

A provider-specific HOME that safely uses the real user's login is future work,
not a supported configuration in this candidate. Do not change the HOME of the
whole Pi Web or Paseo daemon to work around this: that affects other processes
and requires separate design and testing.

Omnigent's own Antigravity engine (`antigravity-native`) runs every conversation in an isolated
Gemini dir where agy's first-run wizard (colour scheme, Terms of Service & Data Use) cannot be
answered. If an earlier `agy` start on the host left a "not onboarded" marker, Omnigent copies it and
every conversation stops at the wizard. `omnigent-agy-onboarding-patch.py` prevents that, and this is
what it means for you: whenever your real `~/.gemini/antigravity-cli/cache/onboarding.json` is not
recorded as complete, each Omnigent conversation is given its own marker that says onboarding is
complete, so agy skips its whole first-run wizard inside those conversations, the Terms of Service &
Data Use screen included. You are not shown that screen there and nothing waits on it. Upstream
already does this when the file is absent; the patch extends it to a file that is present but
unfinished (such conversations used to be broken). Where agy records the data-use choice was not
verified, and neither was which setting applies when the screen is skipped. A terminal `agy` still
shows the wizard until you complete it there, and your own files are
never written. **Run `agy` once in a terminal and answer the wizard yourself.** Whether Omnigent should
instead refuse to start the conversation and ask for exactly that is an open owner decision, not
implemented (docs/OPERATIONS-GOTCHAS.md section 24).

For a normal managed launch, the updated shared-runtime synchronizes Pi skills
and the single `pi_shared_runtime` MCP entry in the caller's global Gemini
configuration. For an Omnigent native session it first synchronizes the global
source, then recognizes only a validated
`$HOME/.omnigent/antigravity-native/<32 hex>/agy-home/.gemini` with Omnigent's
matching pre-existing relay and merges sharing there too. Omnigent's relay and
unowned entries survive; skill directory symlinks are not written through.
Other explicit `--gemini_dir` values pass through untouched. Sharing obeys the
shared package choice and `PI_SHARED_AGY=0`; name conflicts are preserved and
reported. Existing sessions may require restart or skill reload. The wrapper
must be selected by Omnigent's PATH; commands resolved to an existing absolute
binary bypass it. Verify in the intended session/host environment, especially
when another launcher filters PATH.

The source pins the four Google stable 1.5.25 platform URLs and SHA-512 values
captured from Google's official manifests on 2026-12-05. It verifies the archive
before extraction and changes an installer-owned version pointer only after a
successful staged install. Its launch-time SHA-256 guard detects binary drift;
Google's installer says the CLI can self-update, so a changed binary is refused
on the next launch and `./install.sh antigravity` restores the pin. Previously
installed version directories are retained for inspection. SHA-512 was provided
by the same HTTPS distribution service as the archive; it is a checked-in pin,
not an independently signed release attestation.

The installer vendors the coordinated shared-runtime candidate
`0.1.7-antigravity.0` (source `d82f9ec`, SHA-256
`7a4e17b9c4955b03e3c7af8c2cab5446b1dac86a245e90acf1d161aceccfa08e`).
Its resource-sharing configuration respects the existing Pi package choice.
Antigravity can be selected in Agent Connect if its bundled Paseo provider
detects a usable `agy` and authentication in its own environment; existing
user login sharing has not been verified. The 0.18.1 provider uses ACP;
its Full access mode automatically approves requests. Check the selected mode
before a session, and use a permission-prompting mode where supported.

Official references: [download and platforms](https://antigravity.google/download),
[authentication](https://antigravity.google/docs/install/), and
[skill locations](https://antigravity.google/docs/skills/).
