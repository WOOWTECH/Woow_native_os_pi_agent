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
`0.1.7-antigravity.0` (source `7a8cb5f`, SHA-256
`90b08168b521fb61fe6f69205523ec9f212077a0153873d1edac0ef9b5d6036d`).
Its resource-sharing configuration respects the existing Pi package choice.
Antigravity can also be selected in Agent Connect when its bundled Paseo
provider detects the managed `agy` and its login. The 0.18.1 provider uses ACP;
its Full access mode automatically approves requests. Check the selected mode
before a session, and use a permission-prompting mode where supported.

Official references: [download and platforms](https://antigravity.google/download),
[authentication](https://antigravity.google/docs/install/), and
[skill locations](https://antigravity.google/docs/skills/).
