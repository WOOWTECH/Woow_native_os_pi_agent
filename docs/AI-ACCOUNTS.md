# Settings › AI 帳號 (saved Claude Code / Codex logins)

The same page as the HA add-on, Podman and k3s/PaaS packages: sign in to Claude Code
(`claude auth login --claudeai`, code pasted on the page) or Codex (`codex login --device-auth`),
keep several logins, switch with one click. It changes **this install's own logins only**: never a file in the
user's own home (links are replaced, below), and on macOS never the user's own Claude Code keychain item (below).

## Pieces

| What | Where |
| --- | --- |
| Page server (vendored from k3s `4b7638c`: `store.mjs`, `login.mjs`, `server.mjs`, `disabled.mjs`) | `rootfs/lib/pi-ai-accounts/` → `$PI_AGENT_HOME/lib/pi-ai-accounts/` (stage `wire`) |
| Native glue (`native.mjs`) and the macOS keychain backend (`keychain.mjs`) | same folder |
| Page (`index.html`, `app.js`, `style.css`, byte-identical to k3s/Podman) | `rootfs/share/pi-ai-accounts/` → `$PI_AGENT_HOME/share/pi-ai-accounts/` |
| Pi Web patch, applied after `combined.adapter.patch` (pinned: `PIN_AI_ACCOUNTS_PATCH_SHA256`) | `rootfs/pi-web/native-ai-accounts.patch` (stage `piweb`; recorded in the prebuilt artifact's receipt) |
| Socket (owner-only, `0600`) | `$PI_AGENT_DATA_DIR/ai-accounts.sock` |
| Saved logins (`0700` folders, `0600` files) | `$PI_AGENT_DATA_DIR/ai-accounts/` |

The patch adds the tab (an iframe of `/ai-accounts?embedded=1`, mounted only while open), Next routes that forward
`/ai-accounts`, `/ai-accounts/{app.js,style.css}` and `/api/ai-accounts` to the socket, `/ai-accounts` in the
`proxy.ts` matcher (so the Host check and `PI_WEB_PASSWORD` protect the page, which carries the page token), and a
call in `instrumentation-node.ts` that starts the page server **inside the Pi Web server process**: it stops with
Pi Web (a login CLI in progress is stopped with it), and Pi Web never fails to start because of it (a failure is
logged as `AI accounts: page unavailable (<code>)`, and the tab answers `503 AI_ACCOUNTS_UNAVAILABLE`).

**Pi Web 0.25.0 (native 0.2.25).** The patch was made again on top of the combined adapter of Omnigent plugin
0.3.50-antigravity.0: the four new files are unchanged; the tab's icon moved to `components/SettingsSectionIcon.tsx`
(where Pi Web 0.25.0 keeps the icons), and the hunks of `SettingsPanel.tsx`, `lib/settings-navigation.ts`,
`instrumentation-node.ts`, `app/settings.css` and the `proxy.ts` matcher follow the new files. Pi Web 0.25.0 also
sets `Content-Security-Policy: frame-ancestors 'self'` and `X-Frame-Options: SAMEORIGIN` on every page answer of
`proxy.ts` (upstream #1827), and a header set there replaces the route's header of the same name: the page server's
own, stricter policy (`default-src 'none'; script-src 'self'; ...; frame-ancestors 'self'`) was replaced by
`frame-ancestors 'self'` alone (found by `tests/ai-accounts-piweb-live.mjs` on the first 0.25.0 build). So the patch's
`proxy.ts` hunk leaves the framing headers off for a request to `/ai-accounts` or `/ai-accounts/*` that goes on to the
route (the page keeps its own policy, which already says `frame-ancestors 'self'`), and keeps them on its refusals
and redirects. The tab is a same-origin iframe, so it is not affected by the framing rule; a launcher that frames Pi
Web from another origin (`PI_WEB_FRAME_ANCESTORS`) would see the tab blank, because the page server allows only
`'self'` (not tried).

A second Pi Web of the same install does not take over a live socket (`SOCKET_IN_USE`); a socket file left behind
is replaced at the next start, which also removes the private folder of a login that was cut off. Such a file is
left by a Pi Web that was killed, and also after a normal stop through the launcher (SIGTERM to `pi-web-start.sh`
and the Omnigent launcher it starts, measured on 0.2.22): harmless, as nothing answers on it and it is owner-only.

`PI_AI_ACCOUNTS_ENABLED`: unset or exactly `true` serves the page; any other value serves the fixed notice of
`disabled.mjs` (no store, no login, nothing read). k3s needs `true` set explicitly by its chart; a native install
has no chart, so the page is on by default.

## Links into the real home (`linkPolicy: 'contain'`)

`pi-agent-adopt-logins` links `$PI_AGENT_HOME/home/.codex/auth.json` (and on Linux
`.claude/.credentials.json`) to the user's own files. The shared `store.mjs` writes through links by default
(`linkPolicy: 'follow'`, what HA/Podman/k3s do). Native passes `linkPolicy: 'contain'` with
`containRoot: $PI_AGENT_HOME`:

- a login, switch or sign-out made on the page **replaces such a link with a regular file of this install**; the
  user's own file is never written, renamed or removed (tests: `tests/ai-accounts-contain.test.mjs`);
- the linked login is saved first, so it can be switched back to (as a regular file). Switching back gives a
  snapshot: the copy of the moment it was saved, which no longer follows the user's own file, and whose tokens the
  user's own CLI may already have refreshed (and so made stale). To follow the user's file again, delete the regular
  file of the install and run `pi-agent-adopt-logins` again;
- a whole folder that is a link out of the install is refused (`STORE_UNSAFE`);
- links that stay inside the install are written through as before.

After that, `pi-agent-adopt-logins --undo` finds no link to remove for that file (it only removes links it made);
the install keeps the login that was chosen on the page. Running `pi-agent-adopt-logins` again leaves a regular
file alone ("exists and is NOT a link").

## macOS

Claude Code keeps its tokens in the keychain, not in `.credentials.json`. The wire stage links the user's own
`~/Library/Keychains` into the scoped home (without it Claude Code finds no keychain at all), so before 0.2.22's fix
the install's Claude Code used the same keychain item as the user's own Claude Code, `Claude Code-credentials` for
the account `$USER`, and a switch or sign-out on this page changed or deleted the user's own login (0.2.22
acceptance, finding K1). The owner chose keychain support with isolation (round 2 of that acceptance, 2026-12-22):

- **The install has an item of its own.** On a Mac `pi-agent-env.sh` exports
  `CLAUDE_SECURESTORAGE_CONFIG_DIR=<physical PI_AGENT_HOME>/home/.claude` for every Claude Code of the install (the
  `claude` wrapper, `pi-web-start.sh` and so Pi Web, the Omnigent host and the Paseo daemon, `pi-omnigent`,
  `pi-paseo`); a value from outside is replaced. Claude Code 2.1.296 (read from its darwin arm64 and x64 binaries)
  then uses the item `Claude Code-credentials-<first 8 hex digits of sha256(that folder, NFC)>` and keeps its
  plaintext fallback and its write lock in that folder; nothing else moves (`.claude.json`, settings and projects
  follow `HOME`, which `CLAUDE_CONFIG_DIR` would have changed). `native.mjs` names the same item for the page, even
  when Pi Web was started without the variable.
- **The user's item is refused.** `keychain.mjs` gets `ownItemOnly`: the item `Claude Code-credentials` is never read,
  written or removed (`KEYCHAIN_ITEM_REFUSED`). The plaintext file it removes next to a write must be inside the
  install (`containRoots`, `STORE_UNSAFE`, checked before anything changes).
- **Login runs** set `CLAUDE_CONFIG_DIR` to their own folder and do not get `CLAUDE_SECURESTORAGE_CONFIG_DIR`, so their
  item is `Claude Code-credentials-<sha256(folder)[0:8]>`, read and removed right after.
- **Upgrade from 0.2.21.** An install whose Claude Code used the user's login is signed out after the upgrade (the page
  shows no Claude Code login, and Omnigent conversations with Claude Code ask for a login): sign in once on this page.
  Nothing is copied from the user's item; a copy would share its refresh token with the user's own Claude Code, and
  each side's refresh could end the other's login.
- **Session home on** (`docs/SESSION-HOME.md`): a session that runs with the user's own HOME keeps the user's own
  Claude Code login (the `claude` wrapper drops the variable), as on Linux it keeps `~/.claude/.credentials.json`.
  The page does not reach those sessions, on either system (below).
- **What is shared still.** The install's item lives in the user's login keychain, which is a file outside the install
  that gains that one item. Claude Code's per-user item `Claude Code-device-keys` (device keys, not a login) is not
  named after a folder, so the install's Claude Code shares it with the user's; the page never touches it. The two
  do not share its write lock: Claude Code 2.1.296 (read from its darwin binary, not exercised) takes that lock in the
  folder of `$HOME/.claude/.device-keys.json`, which is `<PI_AGENT_HOME>/home/.claude` for the install's Claude Code
  and `~/.claude` for the user's, and each rewrites the whole item. Writes made at the same moment by both could lose
  one side's entry.
- **`pi-agent-adopt-logins`** adopts no Claude Code login on a Mac any more (no link to `~/.claude/.credentials.json`,
  which would be the install's plaintext fallback, and no account block from `~/.claude.json`); it says to sign in on
  this page. Since 0.2.23 it removes the link to the user's file that it made up to 0.2.21, and `install.sh` runs it
  with `--retire-stale-only` (that removal and nothing else) on a Mac, so an upgraded install no longer uses the user's
  login through that link. On Linux it merges the user's account block only while the install's `.claude/.credentials.json` is not
  a regular file holding a login of its own, so a login made on this page keeps naming its own account (`--undo` leaves
  it too; `tests/adopt-logins.sh`).

Tests: `tests/ai-accounts-keychain.test.mjs` and `tests/ai-accounts-native.test.mjs` (a stand-in `security` on
Linux; on the macOS runners the real `/usr/bin/security` with a temporary keychain, `AI_ACCOUNTS_REAL_KEYCHAIN=1`),
`tests/claude-keychain-item.sh` (the variable in every launcher), and on the macOS runners, arm64 and x64,
`tests/macos-claude-keychain.mjs`: in the installed install, a temporary keychain made the default keychain and the
whole search list for the step, the user's item with a sentinel value that the real Claude Code 2.1.296 run as the
user reports as logged in, then the installed page server with a stand-in login CLI (login, second account, switch,
sign-out) and after each step the real Claude Code through `bin/claude` (`claude auth status --json`) reporting
exactly the page's account, or none once signed out; the user's item stays byte-identical and the user's files
unchanged. The same step run with the files of `e651bdd` must find the defect (negative control). Codex on macOS uses
the file store (the page writes `cli_auth_credentials_store = "file"` for its logins) and is contained like on Linux.

## Not covered

- Session home on (`docs/SESSION-HOME.md`): Omnigent conversations run with the user's real HOME, so the page's
  switch does not reach them; the page does not say so yet.
- `litellm.env` exporting `ANTHROPIC_AUTH_TOKEN` shows the page's generic "extra environment variable" warning.
- Uninstalling keeps `$PI_AGENT_DATA_DIR/ai-accounts` with the data folder.

## Tests

`node --test tests/ai-accounts.test.mjs` (the 18 shared tests) `tests/ai-accounts-disabled.test.mjs`
`tests/ai-accounts-contain.test.mjs` `tests/ai-accounts-keychain.test.mjs` `tests/ai-accounts-native.test.mjs`,
`bash tests/claude-keychain-item.sh`;
with a built Pi Web: `PIWEB_TREE=… node --test tests/ai-accounts-piweb-live.mjs` and, with Playwright and Chromium,
`tests/ai-accounts-piweb-browser.mjs`. CI: `deployment-ci` job `ai-accounts`, and the macOS installer workflow (its
Full installer jobs also run `tests/macos-claude-keychain.mjs` on the install they made).
