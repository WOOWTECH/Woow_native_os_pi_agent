# macOS (native, non-container)

Status as of 2026-11-01, verified on an **M2 MacBook Air, macOS 26.4.1, 8 GB RAM**
(`arm64`), from a clean state — no previous pi-agent install.

## What works natively today

| Piece | State |
|---|---|
| Installer stages `preflight node fetch clis piweb` | ✅ verified on-device |
| Scoped Node 22 (`darwin-arm64`) | ✅ installed under `$PI_AGENT_HOME`, system Node untouched |
| Claude Code 2.1.296 + Codex 0.162.1 | ✅ run natively (`claude-code-darwin-arm64`, `codex-darwin-arm64`) |
| pi-web built from source + Omnigent/Paseo settings patch | ✅ both settings routes compile; `node-pty` uses the `darwin-arm64` prebuild |
| CJK path patch | ✅ applied |
| Skill / MCP sharing (`pi-agent-share-state.mjs`) | pure Node, no platform assumptions |
| launchd user agent | installer writes `~/Library/LaunchAgents/io.woowtech.pi-agent.plist` |
| Omnigent / Paseo **plugin** runtime | ✅ installs and runs; what it took: [What the plugins actually needed](#what-the-plugins-actually-needed-measured-not-predicted) and [Connecting to Omnigent on macOS](#connecting-to-omnigent-on-macos) |

## Host requirements

**Neither Homebrew nor the Command Line Tools is required for the `.pkg`
install** (the prebuilt pi-web path). What runs is part of macOS itself —
`curl`, `bsdtar` (which reads `.tar.xz` through libarchive, so no `xz` binary is
needed), `/usr/bin/perl` and `/usr/bin/ruby` with its Fiddle module (one system
call that replaces the scoped Node atomically) — or is installed scoped under `$PI_AGENT_HOME`:
its own Node, the pinned **uv** binary, uv's own CPython for the Omnigent venv,
a `flock` shim and the bundled `tmux`.

Be careful what "part of macOS" means here: `/usr/bin/git` and
`/usr/bin/python3` exist on every Mac, but without the Command Line Tools they
are **installer stubs** that open a dialog and fail. So `command -v python3`
proves nothing. The installer and the service avoid both:

- **uv** is the pinned standalone binary from astral-sh/uv releases, verified per
  target triple against `lib/pins.sh`, and installed to `$PI_AGENT_HOME/bin/uv`.
  It used to be bootstrapped with `python3 -m venv` + pip. Being on `PATH` also
  matters for the Omnigent plugin: when it finds no `uv`, it bootstraps one with
  `python3 -m pip` itself (`src/installer.mjs`), which on a stub-only Mac blocks
  the Omnigent tab.
- **`pi-web-start.sh`** runs the model-options patch under the omnigent tool's
  own interpreter rather than `python3`.
- **Building pi-web from source** (the git-clone track) does need git and a
  compiler, and says so up front instead of tripping the stub.
- **uv's rename of libpython.** Right after it unpacks CPython, `uv python
  install` runs `install_name_tool -id`, found through `PATH`, and that is a stub
  too. On a Mac without the tools the omnigent stage puts a stand-in ahead of it
  for that one call. All that is lost is the rename, from the shipped
  `@rpath/libpython3.12.dylib` to the full path, which only something linking
  against this libpython would notice. The interpreter finds it through its own
  rpath. v0.2.6 and earlier open the dialog here, once.

- **Claude Code's `git`.** It runs `git` whenever it starts to work, though not
  for `--version` or `auth status`, and a connected Omnigent host starts `claude`
  by itself about every 3 minutes. On the stub, that brings the dialog back within
  3 minutes of each Cancel. On a Mac without the tools, the `claude` wrapper puts
  `bin/no-dev-tools/git` ahead of the stub, for itself and what it starts. That
  answers like a missing git (exit 127) and says how to get the tools, so **an
  agent under Claude Code has no git until they are installed**. Once they are
  (`xcode-select --install`) it runs the real one, even for a claude that was
  already running. A Mac with the tools, or with another git first on `PATH`, is
  left alone. v0.2.6 and earlier keep opening the dialog.

Measured with the tools moved away (`docs/TESTING.md`, "The published v0.2.6 pkg
on Intel Macs"): with those stand-ins, the install, its first boot, the idle
service, `pi-omnigent`, Claude Code, Codex and Pi open no dialog. A `git` that an
agent runs under Codex or Pi has no stand-in: it goes to the stub, and macOS offers
the tools.

`tmux` is **bundled in the `.pkg`**: Omnigent's native Pi harness runs the Pi
TUI inside a private tmux server, and Omnigent finds it with
`shutil.which("tmux")` — plain `PATH` order, where `$PI_AGENT_HOME/bin` comes
first. See [Bundled tmux](#bundled-tmux). A git-clone install has no bundled
tmux and falls back to Homebrew when present.

Note that a non-login shell (ssh, launchd) does **not** have Homebrew on `PATH`
even when it is installed, so the installer looks in `/opt/homebrew` and
`/usr/local` rather than trusting `PATH`.

**The plugin's python3 probe.** The Omnigent plugin's dependency discovery
resolves `python3` by walking `PATH` and runs `python3 --version` on every
refresh; a failed probe is not cached (`src/installer.mjs`, `locate()` and
`probe()`). On a Mac without the Command Line Tools the first `python3` it meets
is the `/usr/bin` stub, so every refresh of the Omnigent tab would open the
"install command line developer tools?" dialog. On exactly that kind of Mac, the
`wire` stage links `$PI_AGENT_HOME/bin/python3` to the uv-managed CPython the
omnigent stage installed (the base interpreter, not the omnigent venv).
Discovery searches the plugin's own state dirs first (`bin/`, `bootstrap/bin/`
— no `python3` in either) and then pi-web's `PATH`, where `$PI_AGENT_HOME/bin`
leads, so the link is what it runs.

"That kind of Mac" is decided without touching the stub: no
`/Library/Developer/CommandLineTools/usr/bin/python3`, and no `usr/bin/python3`
under the directory `xcode-select -p` reports (`pa_macos_python3_is_stub` in
`lib/common.sh`). `/usr/bin/python3`, `xcrun` and `git` are never run to find
out. A Mac with a real python3 gets no link — one in `$PI_AGENT_HOME/bin` would
shadow it for every agent shell too — and re-running `wire` after installing the
tools removes an earlier link. A `python3` there that the installer did not
create is left alone.

Measured on a simulated tools-less Mac (logging stubs for `python3`, `git`,
`xcrun` and a no-developer-dir `xcode-select`, ahead of `/usr/bin`): a full,
fresh discovery (`pi-omnigent status`, `doctor --json` and `discover({fresh:
true})`) makes **0** stub calls and reports Python 3.12.12 from the link;
without the link the same discovery calls the stub 3 times.

## Bundled tmux

`scripts/build-macos-tmux.sh` builds the tmux that ships in the `.pkg`, for the
architecture of the Mac it runs on, into `dist/tools-macos-arm64/` or
`dist/tools-macos-x64/` (`bin/tmux`, `licenses/`, `BUILDINFO`). The pkg
builder takes that directory as `tools/`, and the wire stage installs
`tools/bin/tmux` to `$PI_AGENT_HOME/bin/tmux`. For Intel Macs see
[below](#intel-macs-x86_64).

**Why not Homebrew's.** It cannot be redistributed: its binary is built for the
host it was poured on (minos 26.0 on the release host, so it will not start on
an older macOS), and it links four Homebrew dylibs — utf8proc, ncursesw 6,
libevent_core and jemalloc — at `/opt/homebrew` paths that do not exist on a
user's Mac.

**What is built.** tmux 3.8 with libevent 2.1.13-stable (core only, no OpenSSL),
utf8proc 2.12.0 and jemalloc 5.4.0 linked **statically**, the system ncurses
from `/usr/lib`, for the build Mac's architecture, `MACOSX_DEPLOYMENT_TARGET=13.0`. Every source
tarball is pinned in `lib/pins.sh` by the sha256 Homebrew records for the same
formula. The build runs with `PATH=/usr/bin:/bin`, so Homebrew's pkg-config
cannot hand configure its ncursesw.

**utf8proc is not optional.** Without it tmux takes character widths from the
system `wcwidth()`, which gets East Asian widths wrong — and the people using
this write Traditional Chinese. The build checks it rather than trusting
configure: the utf8proc symbols must be in the binary, and a private server
must echo `台灣報告` with the cursor at column 8 (four characters, two columns
each), then return it intact from `capture-pane`.

**jemalloc is not optional either.** On macOS, `calloc(3)` sometimes returns a
large allocation that is not zeroed (tmux issue 5385, macOS 26 on Apple
silicon). tmux checks for it — `grid_create()` asserts the fresh grid is clear —
so a tmux on the system allocator aborts now and then, mostly on entering copy
mode, and every session on that server dies with it. One report is "three
aborts in 10 days" at history-limit 50000, which is what Omnigent sets.
Upstream made jemalloc the macOS default in 3.7c.

How it is wired matters. Homebrew builds jemalloc with an **empty** prefix: its
dylib exports plain `malloc`/`calloc`/`free`, so tmux's own calls bind to
jemalloc by symbol while libc's internal allocations (`strdup`, `asprintf`, …)
stay with libc's allocator — and tmux frees pointers libc allocated. This build
keeps jemalloc's macOS defaults instead: the `je_` prefix and the **zone
allocator**. A constructor (`zone_register`, jemalloc's `src/zone.c`) registers
`jemalloc_zone` and promotes it to the *default* malloc zone, so every
`malloc`/`calloc`/`free` in the process, tmux's and libc's alike, is dispatched
to jemalloc by libc's own zone machinery; pointers handed out before the
promotion are still freed by the zone that owns them. Two details make that
true, and the build checks both:

- the archive is linked with `-Wl,-force_load`. Nothing references the object
  file holding the constructor, so a plain static link drops it — tmux links,
  runs, and keeps Apple's `calloc`;
- tmux's single call into jemalloc's own API, `mallctl("version")` in
  `proc.c`, is mapped to `je_mallctl` (`-Dmallctl=je_mallctl`). Nothing else is
  renamed.

The build refuses a binary unless `_je_zone_register` is in it and no
`malloc`/`calloc`/`realloc`/`free` is defined in it, and unless jemalloc
reports serving allocations during `tmux -V` with `JE_MALLOC_CONF=stats_print:true`
— `tmux -V` never calls jemalloc's API, so those can only have arrived through
the default zone.

**Proof at runtime** (2026-11-02, macOS 26.4.1, M2), one private server per
build, history-limit 50000, a pane holding 60,000 lines, then copy mode:

| | jemalloc build | without jemalloc |
|---|---|---|
| `heap <pid>` zones | `jemalloc_zone_0x…` + system zone | system zone only |
| system `DefaultMallocZone` | 169 allocations, 9 KB | 107,813 allocations, 28.9 MB |
| server `-v` log | `using jemalloc 5.4.0-0-g7a34f18…` | — |

The whole history lives in `jemalloc_zone` (which `heap` cannot walk — jemalloc
does not implement zone enumeration — and says so).

**Stress** (`tests/tmux-stress.sh`, 5 minutes each, both builds in parallel):
panes refilling a 50000-line history with wide CJK lines, split/kill/respawn
churn, copy mode walking the full history (top, search, bottom) every
iteration, full captures, clear-history.

| | iterations | copy-mode entries | aborts |
|---|---|---|---|
| jemalloc build | 401 | 371 | **0** |
| without jemalloc | 405 | 375 | **1** |

The abort is issue 5385 exactly: `SIGABRT` from `__assert_rtn` in
`grid_check_is_clear` ← `grid_create` ← `screen_init` ←
`window_copy_clone_screen` ← `window_copy_init` ← `cmd_copy_mode_exec`, at
iteration 27, under half a minute in. Footprint at the end was 132 MB (jemalloc)
vs 176 MB; with a single pane just after entering copy mode it was 63.7 MB vs
31.6 MB, so jemalloc's retained pages can cost memory on a lightly used server.

**The resulting binary** (2026-11-02): 2,449,640 bytes, sha256
`9eb513223ffde23c4662da7ad92f9ad41551abd6ba5a733050f2d0c1e0276f2c`,
`Mach-O 64-bit executable arm64`, minos 13.0, linker-signed ad hoc; it links
only `/usr/lib/libncurses.5.4.dylib`, `/usr/lib/libSystem.B.dylib` and
`/usr/lib/libresolv.9.dylib`. `scripts/build-macos-pkg.sh --sign-app` replaces
the ad-hoc signature with Developer ID + hardened runtime + a secure timestamp.
And the pkg build refuses any payload where `tools/bin/tmux` is not the only
Mach-O.

## Intel Macs (x86_64)

Verified 2026-11-04 on a 2017 13" MacBook Pro (i5-7360U, macOS 13.7.8) and a
2020 MacBook Air (i3-1000NG4, macOS 15.4.1), 8 GB each.

Most of the stack needs nothing: Node, Claude Code, Codex, uv and uv's CPython
all ship darwin-x64 builds, and every native module in pi-web and the Paseo
runtime comes from a prebuild (on the installed MacBook Pro, none under
`build/Release`). The gaps were all Intel-only:

| Gap | On an Intel Mac | Fix |
|---|---|---|
| No `macos-x64` pi-web artifact | pi-web could only be built from source: the Command Line Tools and ~15 minutes | the release workflow builds one on `macos-15-intel` |
| No x86_64 tmux | `build-macos-tmux.sh` refused to run, so no Intel pkg could bundle one, and without tmux the Omnigent dependency check stays `DEPENDENCIES_MISSING` | the script builds for the Mac it runs on (`-arch x86_64`, jemalloc with 4 KiB pages), and the Intel release job publishes `tools-macos-x64.tar.gz` |
| Python dependencies with no x86_64 wheel | cryptography ≥ 49 and argon2-cffi-bindings 26 publish none, so uv builds their sdists: argon2's C build needs the Command Line Tools, and cryptography's Rust build fails even with them (it finds no OpenSSL headers). Both the omnigent stage's venv and the plugin's own `uv tool install omnigent` failed this way | Intel-only pins in the lock at the newest releases with x86_64 wheels (cryptography 48.0.1, argon2-cffi-bindings 25.1.0; see its header), and the plugin's install resolves against that lock: `pi-agent-env.sh` sets `PI_OMNIGENT_UV_CONSTRAINTS`, and the darwin patch passes it as `--constraints`. Since 0.2.19 this is so on every platform, not only on an Intel Mac, and on Linux the model-options hook patch makes the same edit |
| The plugin's 5 s probe | right after its install the plugin runs the new omnigent's `--version` with a 5 s limit, and that first run takes 4–6 s on these Macs (about 0.5 s afterwards). Past the limit: "uv finished, but the managed Omnigent executable is unavailable", and DEPENDENCIES_MISSING until something retries | on x64 the darwin patch runs the new omnigent once, with a 120 s limit, before the probe. `--compile-bytecode` would only bring the first run to 2.6–3.1 s: too little margin while pi-web is still starting |

With those, an Intel install compiles nothing. Both venvs install with
`UV_NO_BUILD=1` (`tests/intel-mac.sh`, section E), and so does an end-to-end
install in the pkg's layout followed by the plugin's dependency install. A Mac
that has never had the Command Line Tools has not been tried; the published pkg
installed from zero on one with them moved away, and compiled nothing
(`docs/TESTING.md`, "The published v0.2.6 pkg on Intel Macs").

**Building the Intel pkg** works on any Mac, Apple silicon included: the pkg
build only copies and signs `tools/bin/tmux`, it never runs it. Unpack the
release's `tools-macos-x64.tar.gz` into `dist/` (it holds `tools-macos-x64/`,
the default `--tools` for an x64 artifact), then:

    scripts/build-macos-pkg.sh --artifact-url <the release's piweb-…-macos-x64.tar.gz> \
        --artifact-sha256 <its .sha256> --sign-app ... --sign ... --notary-key ...

The builder already handled x64 artifacts: it restricts the pkg to
`hostArchitectures="x86_64"` and names it `WoowPiAgent-<ver>-macos-x64.pkg`.

## Portability bugs this found

All four were invisible on Linux and only appeared by running on the Mac:

1. **`mapfile` is bash ≥ 4; macOS ships 3.2.57.** The CJK-patch step died.
   Replaced with `find -print0 | xargs`.
2. **`tar -xJf`** asks GNU tar to shell out to an `xz` binary macOS does not
   have. `-xf` works on both — GNU tar and bsdtar each detect xz themselves.
3. **`stat -c %a` is GNU-only**; BSD stat needs `-f %Lp`.
4. **npm lifecycle scripts need `node` on `PATH`, not just a Node to run npm
   with.** `@anthropic-ai/claude-code`'s `install.cjs` runs through `sh -c` and
   calls a bare `node`; with only a scoped Node the install failed with
   `sh: node: command not found`. On any host that happens to have a system Node
   this works by accident, which is why Linux never showed it.

## Build sizing on small machines

The Next.js build is the only memory-hungry step, and its defaults are tuned for
CI machines: one worker per core, heap sized from total RAM. On an 8 GB laptop
with other work open that swaps the machine to a standstill. The
installer now derives both from the host (`lib/common.sh`):

| RAM | Workers (`CIRCLE_NODE_TOTAL`) | Heap cap |
|---|---|---|
| < 6 GB | 1 | 1536 MiB |
| 6–12 GB | 2 | 2560 MiB |
| > 12 GB | 3 | 4096 MiB |

On the 8 GB Mac the build completed at 2 workers / 2560 MiB. Swap grew to
4.9 GB of 6.1 GB and the machine stayed responsive. Budget ~**1.2 GB** for the
built pi-web tree and ~**560 MB** for the two CLIs.

## What the plugins actually needed (measured, not predicted)

The earlier design note in `DESIGN.md` §6 predicted that both plugins would
break on darwin — `flock` is absent, `/proc` does not exist, and several
`process.platform !== 'linux'` gates throw. Running it on the Mac showed that
prediction was **substantially too pessimistic**, and the difference matters
because it is the gap between "two days of security-sensitive porting" and one
allow-list:

| Predicted to break | Measured on macOS 26.4 / M2 |
|---|---|
| `locked()` → `LOCK_UNAVAILABLE` on every operation | **Never hit.** `status`, `doctor`, `install-host` and `activate` all succeed. `install-host` takes the non-Linux token-lock path by design; the flock helper is not on these paths. |
| Process identity from `/proc` | **Not on these paths either.** It gates host *adoption* and Paseo daemon *recovery*, which need a login first. |
| Omnigent settings tab unusable | **Tab is live**: `active=true`, `phase=new`, all three engines detected with versions, `issue=null`. |
| Paseo runtime linux-only | **Installs and verifies**: `@getpaseo/cli` 0.11.2 with the `darwin-arm64` packages, zero linux packages pulled. |

The **one** real blocker was `src/installer.mjs`:

```js
if (platform !== 'linux' || !['x64', 'arm64'].includes(arch)) {
  issues.push(`This plugin requires a Linux x64 or arm64 container ...`);
  return result();      // <- before any discovery
}
```

That `return` fires before discovery, so every dependency reports missing —
omnigent, uv, python, node and all three engines — and the tab is stuck on
`DEPENDENCIES_MISSING`. Widening that allow-list to include `darwin` is enough
for the plugin to bootstrap its own uv + omnigent and find everything:
`ok: true`, `issues: []`.

Two findings fell out of that:

- **`tmux` was already installed** (Homebrew, 3.8) but invisible, because
  Homebrew is not on `PATH` in a non-login shell or a launchd job. Fixed in
  `pi-agent-env.sh`, which now appends `/opt/homebrew/bin` on darwin — appended,
  so the scoped Node and wrappers still win. Omnigent's native Pi harness
  spawns `tmux` from there too.
- The **bubblewrap warning is noise on macOS**: `bwrap` is a Linux namespace
  tool that cannot exist there, and the advice ("add it to the container image")
  makes no sense on a laptop. Suppressed on darwin.

Both edits live in `rootfs/bin/omnigent-plugin-darwin-patch.mjs`, applied by the
`fetch` stage: version-gated to plugin 0.3.31, exact-anchor (a moved gate is
reported, never half-patched), idempotent, keeps a `.orig`, and never fails the
install — a Mac without it has a degraded Omnigent tab, not a broken agent.
**They belong upstream in `WOOWTECH/pi-omnigent-plugin`**; the patch exists only
until a release carries them, at which point the version gate skips it.

## Still open

- **`LOGIN_REQUIRED`** — the Omnigent server URL and credentials. Exactly where
  Linux sat before they were supplied; not a macOS matter.
- **Paseo is installed but not enabled** (`phase: not_installed`). Enabling it
  exercises the daemon paths, which is where `daemon-identity.mjs` and its
  `/proc` reads finally do matter. Those are the genuinely security-sensitive
  parts (they gate proving which process owns a daemon), and the honest options
  are in the section below. Nothing on the tested path depends on them.

## If the daemon paths are needed later

`/proc/<pid>/environ` is how both plugins prove a daemon inherited *our*
`PASEO_HOME` / Omnigent config rather than merely being a same-uid process of
the right name. There is no darwin equivalent — confirmed, `ps -Eww` yields
nothing useful — and approximating it would be a silent dependency on the target
not being hardened. The options, in order:

1. **Replace the evidence, keep the invariant.** Have the process we spawn hold
   a kernel lock inside the 0700 state dir (darwin's `O_EXLOCK` is ideal and was
   measured to release on SIGKILL), and treat *holding it* as the proof. A lock
   in a directory only we can write is a stronger claim than env equality, and
   it is portable — worth adopting on Linux too.
2. **Fail closed on darwin** for the "adopt an orphan from a previous run" path.
   The user reconnects; nothing is signalled on a guess.

What must not happen is emulating `environ` and calling it equivalent.

Cost to sign off on explicitly if that work starts: `ps -o lstart=` has
**1-second** resolution where Linux reads clock ticks, so a PID recycled within
the same second with the same uid compares equal. macOS pids reach 99998 before
wrapping, so this needs ~100k process creations in one second — infeasible in
practice, but a real reduction in the PID-reuse defence, and `comm` (a full path
on darwin) is the extra evidence that narrows it.

## Testing on a workstation that already uses Omnigent

A laptop is not a container: the test Mac already had **an existing, live
Omnigent installation** — `Omnigent.app` running, a registered host
(`Example-MacBook-Air.local`, with its own `host_id`), session state under
`~/.omnigent` (`codex-native`, `pi-native`, `attachments`), and Claude Code
sessions driven through it. None of that may be disturbed by installing or
testing this.

### The install is isolated, and that is verifiable

`pi-agent-env.sh` scopes `HOME` to `$PI_AGENT_HOME/home`, and both plugin halves
resolve the Omnigent config from `$HOME`:

- `src/common.mjs` → `locations()`: `omniDir: env.OMNIGENT_CONFIG_HOME || path.join(home, '.omnigent')`, `home = env.HOME || os.homedir()`
- `src/omnigent.py` → `Plugin.__init__`: `self.home = Path(os.environ.get("HOME", str(Path.home())))`, and it exports `OMNIGENT_CONFIG_HOME` to its children

So the service's view is its own, and it is empty until someone connects it:

```
$ pi-omnigent status        # with the install's env, which is how pi-web runs it
  host.id=null  server=null  phase=new
```

Measured against the existing installation: its `host_id`, server and
credentials are **not** visible to this install, and a full checksum comparison of
`config.yaml`, `auth_tokens.json`, `install_ledger.backfill.json`,
`telemetry.json` and `.update_check.json` before and after the whole install and
test run came back identical, 6/6.

**What that does not cover:** the *server's* view. File isolation says nothing
about the host registration, which the server keys by name — see
[Host names must differ](#host-names-must-differ).

### The footgun this exposed, and the fix

`pi-omnigent` and `pi-paseo` used to be **symlinks** straight to the plugins'
`cli.mjs`. A symlink runs with the *caller's* `HOME`, so the same command typed
in an ordinary shell resolves `~/.omnigent` to the real account — which is
exactly how the existing installation's `host_id` first showed up in a `status`
probe during this work. `status` only reads, but `connect` or `initialize` would
have written to that live host.

They are now wrapper scripts that source `pi-agent-env.sh` before exec'ing the
CLI, so the plugin can only reach this install's state no matter which shell it
is started from. Verified from a plain shell with the real `HOME`:

```
$ ~/.local/share/pi-agent/bin/pi-omnigent status
  host.id=null  server=null       # isolated
```

An older install's symlinks are removed by the `wire` stage.

### Back up before testing on someone's machine

`~/omnigent-backups/<timestamp>/` holds:

| | |
|---|---|
| `critical/` + `critical.sha256` | identity and credentials, copied and checksum-verified — this is what a restore actually turns back on |
| `omnigent-full.tar.gz` | the whole `~/.omnigent` tree, minus lock files |
| `RESTORE.md` | the host id, and the exact commands for restoring either just the identity or everything |

The existing installation's Omnigent daemon is **not** stopped for the snapshot —
that would interrupt its running sessions — so the large session trees are a live
best-effort copy while the small identity files are verified byte-for-byte
(`tar` reported zero warnings on this run, and the critical files were checked
again *inside* the archive).

### One real near-miss, and the guard added because of it

Running the model-options patch **without `--tool-dir`** during this work applied
it to `~/.local/share/uv/tools/omnigent` — the test Mac's **own live
Omnigent install** (python3.13), not the scoped one (python3.12). `DEFAULT_ROOTS`
contains that path because inside the container it *is* the right target (HOME is
the data volume there); on a workstation it is somebody's running Omnigent.

It restored cleanly from the `.orig` the patch keeps — 0 residue, upstream
function back, syntax valid, `import` returning 9 models, `Omnigent.app` never
interrupted — but the right answer is for that to be impossible. The patch now
refuses any root outside `PI_AGENT_HOME` when that variable is set, and says so:

```
skipping ~/.local/share/uv/tools/omnigent: outside PI_AGENT_HOME
  (~/.local/share/pi-agent) — refusing to patch another install
found omnigent under ~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent
```

Container behaviour is unchanged: nothing sets `PI_AGENT_HOME` there, so the
search works as before (verified — the Linux host still resolves the same path).

## Connecting to Omnigent on macOS

`pi-omnigent connect` failed on macOS with `LOCK_UNAVAILABLE` long before any
`/proc` code was reached. The cause is one line in the plugin's `src/common.mjs`:

```js
const executable = ['/usr/bin/flock', '/bin/flock'].find(candidate => fs.existsSync(candidate));
if (!executable) throw Object.assign(new Error('Linux util-linux flock is required.'), { code: 'LOCK_UNAVAILABLE' });
```

macOS ships no `flock(1)` at all, and `/usr/bin` is SIP-protected, so one cannot
be linked into either path. Upstream `main` (after PR #28) still has this line —
that PR fixed the installer's platform gate, not the lock.

### Why this is one line and not the M1 port

Reading the whole of `locked()` matters here, because the obvious conclusion is
wrong. The lock also calls `processIdentity()`, which reads `/proc/<pid>/stat`
and `/proc/sys/kernel/random/boot_id` — so it looks like connecting needs the
full `/proc` port. It does not:

- `processIdentity()` is **already wrapped in `try { … } catch { return {} }`**, so
  on darwin it yields `{}` and the owner record is written as `{ pid }` alone.
- `legacyLockAlive()` degrades to a 60-second mtime window on any throw.

Both are upstream behaviour on any platform where `/proc` is absent. So **no
ownership check is weakened or skipped by this patch** — the only thing missing
was the binary.

The fix adds a PATH fallback for `flock(1)`. That keeps `locked()` the *kernel*
lock its own comment promises, rather than downgrading it to an advisory file.

What it finds is `rootfs/bin/flock`, a `/usr/bin/perl` stand-in that the wire
stage installs into `$PI_AGENT_HOME/bin` on macOS only. On Linux it would shadow
util-linux's real flock for every agent shell. It implements exactly the form
the plugin uses — `flock [-n] [-x] [-E code] [--] <file> <command...>` with
flock(2) `LOCK_EX|LOCK_NB` — and refuses anything else with exit 64. Homebrew's
`discoteq/flock` honours the same contract, but requiring Homebrew for an
app-scoped install is the wrong trade, and every Mac has `/usr/bin/perl`. One
deliberate difference: Perl marks descriptors close-on-exec, so the command does
not inherit the lock. This process holds it until the command exits, which is
util-linux's `-o` behaviour. The plugin's helper exits when its stdin closes, so
the two agree on every path the plugin uses.

The `-n -E 75` contract that `locked()` depends on is asserted by
`tests/darwin-premises.mjs` (§6), not assumed. It resolves flock the way the
plugin will (its two hard-coded paths, then `PATH` with `$PI_AGENT_HOME/bin`
first) and asserts three things: that the shim is the one picked, ahead of any
Homebrew flock; that the holder prints `LOCKED`; and that a contender exits 75
without running, with the lock released when the holder exits. A change that
broke either flag would otherwise break `connect` silently.

### Result

```
$ pi-omnigent connect --server <server> --username … --password-stdin
{ "ok": true, "phase": "needs-verification",
  "host": { "id": "<host id>", "name": "Example-MacBook-Air.local", "connected": true } }
```

The existing installation's five **local** identity/credential files still match
the pre-connect snapshot byte-for-byte. That is all this measurement covered. An
earlier version of this section went on to call the new host "separate" and the
existing installation's registration "untouched" — the *server's* side was never
looked at, and it turned out not to be separate: both hosts carried the same name.
See [Host names must differ](#host-names-must-differ) below. (The name in the
output above is the machine's own hostname, which is what a v0.2.1 install
registers; v0.2.2 registers `<hostname> (pi-agent)` instead.)

Two things remain before the three engines are usable through Omnigent on a Mac,
neither caused by the installer:

1. **Each engine still needs its own login** on that machine (`claude auth login`,
   `codex login --device-auth`, `pi` → `/login`) — Omnigent registers these
   providers as `kind: subscription`, so connecting the host grants no models.
2. **`managerRunning` stays false.** The host manager's ownership checks in
   `src/omnigent.py` do read `/proc` (4 sites) with no try/catch fallback, and
   that is still the M1 port.

### Host names must differ

An earlier version of this section called the shared name a "wrinkle": two hosts
with one display name, "distinguishable only by host id", and "nothing functional
depends on it". **That is wrong.** The server identifies a host by its `host_id`
*and*, per account, by its name. A daemon that connects under a name another host
of the account already holds makes the server delete that host's registration,
create a new one and repoint the conversations bound to it; the other daemon does
the same to it when it reconnects. On the test Mac a scoped install and the existing
Omnigent installation, both named `Example-MacBook-Air.local`, took each other's registrations —
and the conversations bound to them — away over and over. The mechanism, the
symptoms and the recovery are in
[`OPERATIONS-GOTCHAS.md`](OPERATIONS-GOTCHAS.md) §13–§15.

Mechanically: omnigent reads `host.name` from the host config
(`$PI_AGENT_HOME/home/.omnigent/config.yaml` for this install) and falls back to
the machine's hostname when there is none. The plugin removes `OMNIGENT_HOST_NAME`
and `OMNIGENT_HOST_ID` from the environment of the host it starts, so that file is
the one place the name can be set; `connect` takes no name.

Since v0.2.2 a machine can run a second host in two deliberately different ways.

**A. Side by side — the default.** The new install next to a host that keeps
running: an Omnigent app, an older pi-agent. `wire` gives the install its
own name, `<hostname> (pi-agent)`, so the server sees two hosts and neither touches
the other's registration or conversations. There is nothing to do.

```
pi-agent-host-name check            # the name, and whether it can collide
pi-agent-host-name set "Some name"  # change it (then: pi-agent restart)
```

An install that already had a name is not renamed — it may be registered and in
use. If that name equals the plain hostname, `wire` and `check` warn about it.

**B. Replacing a host — the same name on purpose.** The new install takes over the
old host's registration so that its conversations follow. In this order:

1. **Stop the old host.** Two live daemons with one name are the problem being
   prevented; the plugin refuses a takeover while the server still shows the old
   host online.
2. **Give this install the old host's exact name:** `pi-agent-host-name set
   "<the name as the host picker shows it>"`.
3. **Connect, naming the host being replaced** by the first 8 (or more) hex
   characters of its id: `PI_AGENT_TAKEOVER_HOST_ID=0a1b2c3d pi-omnigent repair
   --server <url>` (or `connect … --password-stdin` for a first connect). Without
   it the plugin refuses with `HOST_NAME_COLLISION`. **Where to read the refusal:**
   `pi-agent-host-name check` prints it in full — the other host, and this exact
   line with its id filled in. (`pi-omnigent connect` prints only the code;
   `pi-omnigent status` and `repair` print the message as JSON; Settings →
   Omnigent shows a short hint pointing at `pi-agent-host-name check`.) `1`,
   `true` or a mistyped id do not work, and neither does one that does not cover
   every host that has the name.
4. **Then session home:** `pi-agent-session-home enable`, `restart`
   ([`SESSION-HOME.md`](SESSION-HOME.md)), so the conversations run with the user's
   own HOME rather than the scoped one.

**On macOS, mode B is `pi-agent-session-home cutover`, not the four manual steps.**
Step 4 used to be the obstacle (`pi-agent-session-home` was Linux/systemd only), and
doing steps 1–3 without it would move the conversations to a daemon that runs them
under the **scoped HOME** — the situation `SESSION-HOME.md` measured on a Linux
workstation: MCP servers 15 → 0, Claude Code plugins 3 → 0, no git identity, no
`gh` or SSH keys. A Mac that has used Omnigent for a while runs its own host as the
launchd job `ai.omnigent.host`, and `cutover` replaces that job by *adopting its
identity*: this install's host takes over the old `host_id` **and** name, so the
server sees the same host reconnect and every conversation stays bound to it. It also
retires the old launchd jobs reversibly (the plists are moved, never deleted), runs the
plugin's own `repair` so its connection receipt follows the new identity, starts the
host with session home, and verifies on the **server** that the host is online under
its old name with every conversation still bound. Any failure rolls everything back;
`uncutover` undoes it later. Start with `pi-agent-session-home cutover --dry-run`
(read-only); the order, the rollback and the runbook are in
[`MACOS-CUTOVER.md`](MACOS-CUTOVER.md). The plugin guard accepts it: a server row
that carries this host's own id is not a collision.

*Status:* exercised in a sandbox (real launchd jobs, fake hosts, a stub of the server
API), and run for real against a live Omnigent server and a live `ai.omnigent.host` on
two Apple silicon Macs on 2026-11-03 (16 and 39 conversations, all still bound afterwards;
docs/RELEASE-0.2.3.md), with real-machine runs since then in docs/TESTING.md. The first
run on your own Mac is still a test: keep the backups it writes.

What the guard does and does not cover (it covers the hosts the *plugin* starts,
not one started by hand), and why it fails closed when the server cannot be asked,
is in `OPERATIONS-GOTCHAS.md` §13.

## Adopting the user's existing engine logins

A workstation usually already has these engines logged in — and the scoped HOME
that keeps this install out of the user's own files is exactly what hides those
logins from it. `pi-agent-adopt-logins` closes the gap where it safely can.

**First, a measurement trap.** Over SSH every engine looks logged out:

```
$ claude auth status          # over ssh, the user's own binary and HOME
  loggedIn: false
$ security show-keychain-info ~/Library/Keychains/login.keychain-db
  User interaction is not allowed.
```

The login Keychain is locked for a non-GUI session, so that `false` is a **false
negative** — the same command in the GUI session (`launchctl asuser <uid>`)
returns `true`. Any claim about engine auth that was measured over SSH is void.
`codex` is worse: its shebang needs a `node` that an SSH PATH does not have, so
it fails for a third unrelated reason.

**What is adopted (0.2.22):**

| Engine | Where the credential lives | Adopted on a Mac? |
|---|---|---|
| codex | `~/.codex/auth.json` | **Yes** — symlinked; verified `Logged in using ChatGPT` |
| pi | `~/.pi/agent/auth.json` | **Yes** — symlinked |
| claude | login Keychain, item `Claude Code-credentials` | **No, since 0.2.22** — sign in once on Settings › AI 帳號 › Claude Code |

They are **symlinked, not copied**: these tokens refresh, and a copy silently
pins an old one.

**Claude Code on a Mac is not shared with the user's own Claude Code (0.2.22).**
Up to 0.2.21 the install's Claude Code used the user's own keychain item, so
it was signed in with the user's login without doing anything (the history is
below). That also let Settings › AI 帳號 switch and delete the user's own
login (0.2.22 acceptance, finding K1). Since 0.2.22 `pi-agent-env.sh` gives
every Claude Code of the install a keychain item of its own,
`Claude Code-credentials-<8 hex digits>`, named after
`$PI_AGENT_HOME/home/.claude` (`CLAUDE_SECURESTORAGE_CONFIG_DIR`;
[`AI-ACCOUNTS.md`](AI-ACCOUNTS.md), section "macOS"). So:

- **A fresh install on a Mac starts signed out of Claude Code.** Sign in once on
  Settings › AI 帳號 › Claude Code (`claude auth login` in a terminal of the
  install works too). The login is kept in the install's own item; the user's
  own Claude Code login outside Pi Agent is never read, changed or removed.
- **After the upgrade from 0.2.21 or earlier**, an install that used the user's
  login is signed out of Claude Code: the page shows no Claude Code login and
  Omnigent conversations with Claude Code ask for a login. Sign in once on the
  page. Nothing is copied from the user's item, on purpose: a copy would share
  its refresh token with the user's own Claude Code, and each side's refresh
  could end the other's login. An account block that an older
  `pi-agent-adopt-logins` copied into the install's `.claude.json` stays there,
  holds no tokens, and the page's login replaces the account it names.
  If that older script had also linked the install's
  `.claude/.credentials.json` to the user's `~/.claude/.credentials.json`
  (it did so when the user had that plaintext file), 0.2.22 kept the link and
  so kept using the user's login and refresh token. Since 0.2.23 the
  installer's `wire` stage removes exactly that link on a Mac
  (`pi-agent-adopt-logins --retire-stale-only`), so such an install is signed
  out after the upgrade as well. A regular file there (a login made on the
  page) and a link that points anywhere else are left alone.
- **`pi-agent-adopt-logins` adopts no Claude Code login on a Mac** any more: it
  links Codex and pi as before, and for Claude Code it makes no link to
  `~/.claude/.credentials.json` (that path in the install is now Claude Code's
  own plaintext fallback) and copies no account block from `~/.claude.json`; it
  says to sign in on the page. Since 0.2.23 a normal run also removes the link
  to `~/.claude/.credentials.json` that it made itself up to 0.2.21 (only a
  link that points exactly at the user's file, the same test as `--undo`), and
  `--retire-stale-only` does only that, adopting nothing (`install.sh` runs it
  on a Mac; on Linux it does nothing). On Linux it still links
  `~/.claude/.credentials.json` and merges the account block, but not once the
  install has a login of its own there (a regular file, as the page writes it):
  that login's account block is left alone, by `--undo` too
  (`tests/adopt-logins.sh`).
- **A session-home session** ([`SESSION-HOME.md`](SESSION-HOME.md)) runs with the
  user's own HOME and so keeps the user's own Claude Code login.

**History: how the install came to use the user's keychain at all (before
0.2.22).** Claude Code needed one link, not a login — and the search for it
went wrong in an instructive way. Every "adopt the credential" theory was disproved by
measurement in the GUI session:

| Theory | Test | Result |
|---|---|---|
| The Keychain is per-HOME | same binary, real HOME | `true` — the Keychain is reachable |
| A different binary breaks the Keychain ACL | scoped binary, real HOME | `true` — the binary is irrelevant |
| The account block in `.claude.json` is the gate | clean HOME + full copy of the real `.claude.json` | `false` |
| `machineID` binds the credential | scoped HOME with the real `machineID` | `false` |
| The whole `~/.claude` directory is the gate | clean HOME + full copy of `~/.claude` too | `false` |
| An env var can redirect it | `CLAUDE_CONFIG_DIR`, `CLAUDE_CODE_HOME` → real | `false` |

Every row varied something inside Claude Code while holding one variable fixed
without noticing it: **`$HOME` is also where macOS looks for the Keychain
itself.** `/usr/bin/security` says so directly:

```
HOME=<scoped>  security default-keychain → "A default keychain could not be found."
HOME=<real>    security default-keychain → /Users/<user>/Library/Keychains/login.keychain-db
```

and `securityd` logs `MacOS error: -25307` (`errSecNoDefaultKeychain`) for each
attempt. The scoped home has no `Library/Keychains`, so **no** keychain
operation from this install can work — reads included. That is the whole bug:

- "Not logged in" was a **failed read**, not an absent credential.
- `claude auth login` failing with *"Couldn't save your login. If your Mac's
  keychain is locked, unlock it and log in again"* was a **failed write**. The
  keychain was neither locked nor ACL-restricted; the message sends you to the
  wrong place, and it cost a long detour through ACL and launchd-session
  theories before `security` was asked the plain question.

The fix is one symlink, created by the `wire` stage:

```
$PI_AGENT_HOME/home/Library/Keychains -> ~/Library/Keychains
```

Up to 0.2.21, after it, with **no login at all**, the scoped install reported
`loggedIn: true, authMethod: claude.ai` — it read the user's own item. Since
0.2.22 the link is still needed (it is how the install's Claude Code finds the
login keychain at all), but the install's Claude Code uses its own item in that
keychain, so a fresh install reports `loggedIn: false` until someone signs in
on the page (the macOS CI step `tests/macos-claude-keychain.mjs` checks both:
the install starts signed out while the user's item is there, and the user's
item stays byte-identical). Only this one directory is shared; the data dir,
sessions, `.omnigent` host identity and the shared skills/MCP tree stay
scoped. `tests/darwin-premises.mjs` §7 asserts the link, because the failure
mode impersonates a login problem.

One caveat worth knowing: the Omnigent host process caches engine readiness, so
after a new login it can still report `needs-auth` until it is restarted
(`omnigent host stop`, then pi-web through its launcher shim). Measured after
that (0.2.x, with the user's item): `claude ready=True` with
`opus, fable, sonnet, haiku`, and `verify --engine claude` → `ok=True` on
`claude-opus-5-5`.

`pi-agent-adopt-logins --undo` removes the links it made, and it never writes
to the real home — verified: the existing Omnigent installation's files stayed 6/6 after the run.

## Double-click PKG entry and candidate acceptance (2026-11-14)

The package now installs **Applications → Pi Agent.command** and **Pi Agent
Repair.command**. They open Terminal for stage output and errors; once the
existing user launchd job is loaded and HTTP responds, the normal entry opens
the browser. This is a shell entry, not a new Electron app or `.app` bundle.
The Installer conclusion page points to both entries.

Postinstall still performs setup in the console user's GUI session, with that
user's HOME. Setup also writes `<install>/logs/macos-setup.log`; root's wrapper
log remains `/var/log/woow-pi-agent-install.log`. Reopening the normal entry
retries an incomplete setup. Repair reruns the existing installer; it does not
remove data, reset logins, or change the launchd label `io.woowtech.pi-agent`.
It reads an existing plist's `PI_AGENT_HOME` and `PI_WEB_PORT` first
(falling back to the saved `pi-web-port` file when needed), and
refuses conflicting explicit locations or an unreadable existing plist.
A kernel lock serializes these two entries and postinstall. Direct invocations
of the shared `install.sh` do not take this new lock; do not run one concurrently.

The package remains an **online installer**. `--artifact-file` can embed the
pi-web tarball with explicit SHA verification at build and before setup, avoiding
a new public staging URL; other dependencies still need internet. Installer's progress bar does not
represent individual downloads; the normal/repair Terminal entry displays real
stage output, not a fabricated percentage. A failed postinstall still fails the
Installer transaction; its staged Applications entry can retry setup. If no
console user is logged in, postinstall fails with instructions to log in and
use that entry. On another account, that entry sets up a separate scoped install.
Custom installs without the standard launchd plist must invoke the helper with
an explicit `PI_AGENT_HOME` to avoid selecting the default location.

For exact build inputs, formal signing gates and the required Mac evidence, see
[PKG candidate acceptance](MACOS-PKG-ACCEPTANCE.md). Linux tests use command
stand-ins and do not establish Finder, Apple trust, or native runtime support.


Embedded formal PKGs also require the pi-web native files to be Developer ID
signed before packaging. Use `scripts/sign-macos-piweb-artifact.sh` with the
original SHA, then pass its **new output SHA** to the builder; see the
[actual notarization failure and signing runbook](MACOS-PKG-ACCEPTANCE.md#sign-an-embedded-pi-web-artifact-build-host-only-python-396-compatible).
The helper is for build hosts only and supports CLT Python 3.9.6 with isolated
`-I` execution. End-user installation does not invoke it.
