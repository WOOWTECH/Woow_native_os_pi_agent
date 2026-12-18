# Antigravity CLI on native Pi Agent

Google's `agy` CLI is separate from Gemini CLI and the Antigravity IDE. On a
new macOS, Ubuntu, or Ubuntu-on-WSL2 install, Pi installs the managed CLI by
default when no existing `agy` is detected. Set `PI_AGENT_ANTIGRAVITY=skip`
to skip it for a full install. Existing Pi installs and existing user `agy`
commands are left alone by the default `auto` choice. The download comes from
Google: about 104 MiB for Linux x64, 304 MiB unpacked. If it fails, the rest of a
fresh install goes on without Antigravity, and the next `./install.sh` tries
again; so does the next run after an interruption. `skip` cancels that.
Where Google cannot be reached, put the platform's archive (the installer names
it) in a directory and set `PI_AGENT_ASSET_CACHE` to that directory.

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

The macOS `.pkg` runs the whole setup by itself and has no way to say `skip`, so a new Pi
Agent comes with agy there; its first page says so. To leave Antigravity out, install from
source instead.

`HOME`, cwd and every argument pass unchanged through the wrapper. It exports two
variables: `PI_AGENT_HOME`, and `AGY_CLI_DISABLE_AUTO_UPDATE=true` (see "The pinned
version"). The installer and the wrapper do not sign in, convert API keys or
configure which tool calls are approved; for Agent Connect's default see
"Permissions in Agent Connect".

## Sign in

Sign in once, and answer agy's first screens (colour scheme, Google's Terms of
Service & Data Use), **in the HOME that will run the conversations**. By default
that is Pi Agent's own HOME, `$PI_AGENT_HOME/home`, and not yours, for Agent
Connect and for Omnigent alike:

```sh
env HOME="$HOME/.local/share/pi-agent/home" ~/.local/share/pi-agent/bin/agy
```

Use the full path: a fresh install does not put the managed `agy` on your own
shell's PATH. Pi Web's terminal already has Pi Agent's HOME, so there the command is
`"$PI_AGENT_HOME/bin/agy"` (a plain `agy` is not found where the login shell sets its
own PATH, as Debian's does).

| What runs agy | Its HOME |
| --- | --- |
| Agent Connect | `$PI_AGENT_HOME/home` |
| Omnigent | `$PI_AGENT_HOME/home`; your own HOME after `pi-agent-session-home enable` (docs/SESSION-HOME.md) |
| `agy` in your own terminal | your own HOME |

The answers to the first screens count only for the HOME they were given in, and so
does a login that agy keeps in a file. A login in the macOS Keychain or in a Linux
desktop keyring belongs to your user account and can work in both HOMEs, so a
working login does not show that the first screens were answered there. With
session-home enabled, run agy once in each HOME. Do not change the HOME of the whole
Pi Web or Paseo daemon to share a login; that affects other processes. WSL2 has its
own Linux HOME and keyring: a Windows login does not appear there.

### Linux: Omnigent finds only a login that is kept in a file

On Linux, agy keeps the login in the desktop keyring (Secret Service) when it can,
and in a file when it runs in an SSH session. Omnigent (0.16.0 and 0.23.0) looks only for the
file: `~/.gemini/antigravity-cli/antigravity-oauth-token` or
`~/.gemini/oauth_creds.json` in its HOME. (It also accepts a `GEMINI_API_KEY` in its
environment, but Google says that such a key alone does nothing for agy.)
With a login in the keyring, Agent Connect works, but Omnigent refuses a new
Antigravity conversation (HTTP 412, `harness_not_configured`), and its hint to run
`omni setup` does not help.

Sign in a second time as if over SSH. agy goes by `SSH_CONNECTION`, `SSH_CLIENT`
or `SSH_TTY` being set; the login in the keyring stays as it is:

```sh
env SSH_CONNECTION=1 HOME="$HOME/.local/share/pi-agent/home" ~/.local/share/pi-agent/bin/agy
```

agy then prints a URL and waits for the code you get there. Afterwards
`antigravity-oauth-token` exists (docs/OPERATIONS-GOTCHAS.md, end of section 24). That
is a login in a plain file: only your user account can read it (mode 0600), but every
program you run can.

A host without a keyring, such as a server without a desktop, should not need the second
sign-in: there agy 1.5.25 turns to the file by itself. On 2026-12-15 this was checked as far
as the reading goes, with a message bus that has no keyring service; a whole sign-in on such
a host, or on WSL2, was not tried.

### Omnigent copies the login into every conversation

Omnigent (0.16.0 and 0.23.0) gives every Antigravity conversation a private folder,
`~/.omnigent/antigravity-native/<id>/agy-home/.gemini` in its HOME (0.23.0 builds it below `OMNIGENT_DATA_DIR`, which the
plugin sets to the same `.omnigent` folder), and copies the login
files of that HOME's `~/.gemini` into it (`antigravity-oauth-token`, `oauth_creds.json`,
`google_accounts.json`; mode 0600). Omnigent would remove the folder at one of its later
clean-ups, after the process that ran the conversation has ended, but the bundled plugin keeps
every such folder that holds anything (`docs/OPERATIONS-GOTCHAS.md` section 28), so the copy stays
until the conversation is deleted in Omnigent or, under a 0.23.0 server, archived, closed by an agent or stopped
as a side chat: then the host's own teardown removes the folder, which the plugin does not stop (read in the
code). The copying is Omnigent's own
behaviour; the installer and the wrapper copy no login.

### What Omnigent does when the first screens are unanswered

Omnigent's own Antigravity engine (`antigravity-native`) runs every conversation in an isolated
Gemini dir where agy's first-run wizard (colour scheme, Terms of Service & Data Use) cannot be
answered. If an earlier `agy` start in Omnigent's HOME left a "not onboarded" marker, Omnigent copies
it and every conversation stops at the wizard. `omnigent-agy-onboarding-patch.py` prevents that, and
this is what it means for you: whenever `.gemini/antigravity-cli/cache/onboarding.json` **in the HOME
the Omnigent host runs with** (see the table above) is not recorded as complete, each Omnigent
conversation is given its own marker that says onboarding is complete, so agy skips its whole
first-run wizard inside those conversations, the Terms of Service & Data Use screen included. You are
not shown that screen there and nothing waits on it. Upstream already does this when the file is
absent; the patch extends it to a file that is present but unfinished (such conversations used to be
broken). Where agy records the data-use choice was not verified, and neither was which setting applies
when the screen is skipped. A terminal `agy` still shows the wizard until you complete it there, and
the patch never writes that file.

**So run `agy` once with the command above and answer the wizard yourself before you use Antigravity in
Omnigent.** Answering it in your own HOME does not change anything for Omnigent, unless session-home is
enabled. The repository owner decided on 2026-12-15 to ship this behaviour; the alternative, refusing to
start the conversation and asking for exactly that, is not implemented (docs/OPERATIONS-GOTCHAS.md
section 24).

## What a launch writes

A launch of the managed `agy` that starts a conversation (plain `agy`, `agy -p`,
`agy acp`, `agy remote-control`) shares Pi's skills and MCP servers with agy. `--version`,
`--help` and agy's other commands, such as `agy models`, share nothing. The sharing writes
to `~/.gemini` of the HOME agy is started with, next to what agy itself keeps there:

- one entry, `pi_shared_runtime`, in `~/.gemini/config/mcp_config.json` (a missing file,
  or one that agy left empty, becomes `{}` first);
- one link per shared skill in `~/.gemini/skills` (in
  `~/.gemini/antigravity-cli/skills` when the first is itself a link).

Everything else in there stays as it is. Nothing is installed for it: a Pi package that
is missing stays missing until Pi itself installs it.

agy does not wait for this work. A second process does it and goes on for some seconds
after agy has started, so a skill that Pi got since the last launch can be missing until the
next one. Only the first launch in a HOME, when nothing is shared there yet, waits: 3
seconds at most. If that was not enough it says so in one line, and agy should have the
shared tools the next time. An Omnigent conversation always waits, because its private
folder is made for that one launch; when other launches are writing at that moment, it waits
for them as well, at most 10 seconds at each of its three steps.

If that line comes back at every launch, the second process fails where nobody sees it.
This does the same work in front of you and ends with the reason:

```bash
PI_AGENT_HOME=~/.local/share/pi-agent PI_AGENT_AGY_SHARING=background \
  ~/.local/share/pi-agent/node/bin/node ~/.local/share/pi-agent/bin/pi-agent-agy-session.mjs
```

In `agy acp`, agy itself starts the MCP servers behind a new conversation. Pi's were ready 4
to 8 seconds after the launch, and Agent Connect sends the first message of a new
conversation at once, so **there the first answer can come without Pi's MCP tools; from the
next message on they are there**. `agy -p` had them from the start, also at the first launch
in a HOME. Seen on 2026-12-15 with Paseo 0.18.1, the runtime of Agent Connect, and the real
agy 1.5.25, on the laptop of "Start-up time".

A settings file that is not plain JSON (comments, trailing commas), or whose `mcpServers`
is not an object, is left alone: the launch says so in one line and agy starts without the
sharing.

To take it back, turn the shared package off in Pi, or start a plain `agy` with
`PI_SHARED_AGY=0` in the same HOME: the entry and the links go, and an ordinary
launch puts them back. **Do it last before you delete the install by hand**;
otherwise they stay behind in `~/.gemini` and point to nothing.

For an Omnigent native session the launch updates the HOME's own settings first, then
recognizes only a validated
`$HOME/.omnigent/antigravity-native/<32 hex>/agy-home/.gemini` with Omnigent's
matching pre-existing relay and merges sharing there too. Omnigent's relay and
unowned entries survive; skill directory symlinks are not written through.
Other explicit `--gemini_dir` values pass through untouched. Sharing obeys the
shared package choice and `PI_SHARED_AGY=0`; what already has one of the names is
left alone, and a launch that waits for the sharing says so. Existing sessions may
require restart or skill reload. The wrapper must be selected by Omnigent's PATH;
commands resolved to an existing absolute binary bypass it. Verify in the intended
session/host environment, especially when another launcher filters PATH.

## The pinned version

The source pins the four Google stable 1.5.25 platform URLs and SHA-512 values
captured from Google's official manifests on 2026-12-05. It verifies the archive
before extraction and changes an installer-owned version pointer only after a
successful staged install. SHA-512 was provided by the same HTTPS distribution
service as the archive; it is a checked-in pin, not an independently signed
release attestation.

agy updates itself: in the background at launch, and when asked with `agy update`.
It replaces its own file, if it can write the directory that holds it. The
wrapper checks the file's SHA-256 and refuses a changed one, so
an update used to stop Antigravity until the next reinstall. Two things now keep
the pinned file in place:

- the installer leaves the release directory without write permission, which
  stops both kinds of update;
- the wrapper sets `AGY_CLI_DISABLE_AUTO_UPDATE=true`, which stops the one at
  launch even where the directory is writable.

The wrapper reads the file for that check at the first launch after an install, and again
whenever the file system shows another file or a later change. What it checked last is in
`clis/antigravity/verified`; without that file it checks at the next launch.

`agy update` therefore ends with `Error: directory ... is not fully accessible`.
A newer agy comes with a newer Pi Agent release. If a launch still says `managed
agy changed`, run `./install.sh antigravity`; it restores the pin and keeps the
changed copy for inspection (docs/OPERATIONS-GOTCHAS.md section 26).

Because of the missing write permission, deleting an old version directory, or
the whole install, needs one step first:

```sh
chmod -R u+w ~/.local/share/pi-agent/clis/antigravity
```

To remove only Antigravity, take the sharing back first (see above), then run the
line below. A later `./install.sh` does not bring it back unless
`PI_AGENT_ANTIGRAVITY=install` asks for it.

```sh
cd ~/.local/share/pi-agent && chmod -R u+w clis/antigravity && rm -rf clis/antigravity bin/agy bin/pi-agent-agy-session.mjs
```

An installation that was killed or lost its power may have left up to 430 MB in a folder
`tmp/.pi-agent-agy.` with eight more characters. The next `./install.sh antigravity` deletes
it once it is two days old; if you do not run that any more, delete it yourself.

This does not sign you out of Google. The login stays in the keyring or Keychain, or in the
files named under "Sign in", in every HOME you signed in with; Omnigent's copies are under
`~/.omnigent/antigravity-native`. Delete those files as well if the login has to go.

## Permissions in Agent Connect

**A new Antigravity conversation in Agent Connect starts in Full access: agy runs
commands and changes files without asking.** That is the default of Paseo 0.18.1's
own Antigravity provider, in every app that is paired with this machine and in
anything else that starts a conversation without naming a mode, such as a schedule.
To be asked each time, choose `Default` in the mode menu under the message box
before you send the first message. Checked on 2026-12-15 in the web app against the
real agy 1.5.25: Full access was preselected; in `Default` a shell command waited
for an answer, and after Deny it had not run.

Agent Connect offers Antigravity as soon as `agy --version` answers with a version that is
new enough. That says nothing about the login: without one, only the conversation fails
(see "Sign in").

## Start-up time

This is the time the wrapper and the sharing add before agy itself starts. Measured on
2026-12-15 with a stand-in for agy of the same size, on a busy laptop from 2021, and on the same
laptop with a quarter of one processor core, to have an idea of a small board:

| Launch | Laptop | A quarter of a core |
| --- | --- | --- |
| the first one after an install or an update: reads all 304 MiB for the SHA-256 check | 1.0 to 3.5 s | 4.0 to 8.5 s |
| `agy --version`, `agy models` after that | 0.1 to 0.2 s | 0.4 to 0.7 s |
| `agy acp` (Agent Connect), the first one in a HOME | 2.5 to 3.0 s | 4.1 to 4.4 s |
| `agy acp` after that | 0.2 to 0.4 s | 1.2 to 1.4 s |
| an Omnigent conversation | 2.2 to 2.3 s; 3.4 to 4.6 s when eight start at once | not measured |

The file was in memory already; reading it from a slow memory card takes longer. No ARM board
and no Mac was measured.

Agent Connect gives agy 5 seconds to print its version and 10 seconds to start. If it calls
Antigravity unavailable on a slow machine, run the managed agy once in a terminal with
`--version` (the full path, see "Sign in"): the result of the check is remembered, and the
next try in Agent Connect is fast.

On a Mac where nobody has signed in, a connected Omnigent host starts `agy models` several
times a minute to ask whether that has changed. That is Omnigent's own way to find out. Once
you have signed in it asks much less often.

## Versions and references

The installer vendors the coordinated shared runtime `0.1.7-antigravity.0` (source
`d82f9ec`, SHA-256 `7a4e17b9c4955b03e3c7af8c2cab5446b1dac86a245e90acf1d161aceccfa08e`).
Its resource-sharing configuration respects the existing Pi package choice.

Official references: [download and platforms](https://antigravity.google/download),
[authentication](https://antigravity.google/docs/install/), and
[skill locations](https://antigravity.google/docs/skills/).
