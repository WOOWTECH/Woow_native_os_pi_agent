# Settings › AI 帳號 (saved Claude Code / Codex logins)

The same page as the HA add-on, Podman and k3s/PaaS packages: sign in to Claude Code
(`claude auth login --claudeai`, code pasted on the page) or Codex (`codex login --device-auth`),
keep several logins, switch with one click. It manages **this install only**.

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

A second Pi Web of the same install does not take over a live socket (`SOCKET_IN_USE`); a socket file left by a
Pi Web that was killed is replaced at the next start, which also removes the private folder of a login that was
cut off.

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
- the linked login is saved first, so it can be switched back to (as a regular file);
- a whole folder that is a link out of the install is refused (`STORE_UNSAFE`);
- links that stay inside the install are written through as before.

After that, `pi-agent-adopt-logins --undo` finds no link to remove for that file (it only removes links it made);
the install keeps the login that was chosen on the page. Running `pi-agent-adopt-logins` again leaves a regular
file alone ("exists and is NOT a link").

## macOS

Claude Code keeps its tokens in the login keychain, not in `.credentials.json`. `keychain.mjs` reads and writes the
same item Claude Code 2.1.296 uses (service `Claude Code-credentials`, account `$USER`; a login run, which sets
`CLAUDE_CONFIG_DIR` to its own folder, leaves an item `Claude Code-credentials-<sha256(folder)[0:8]>`, which is read
and removed right after). The plaintext file is only the fallback, as in Claude Code. Tested on the macOS runners with
the real `/usr/bin/security` and a temporary keychain (`tests/ai-accounts-keychain.test.mjs`,
`AI_ACCOUNTS_REAL_KEYCHAIN=1`).

**Owner decision pending:** the wire stage links the user's own `~/Library/Keychains` into the scoped home (so Claude
Code in Pi Agent uses the Mac's login). The keychain item is therefore the same one the user's own Claude Code reads:
switching the Claude Code account on this page also switches it for the user's Claude Code outside Pi Agent. The
`contain` policy cannot apply to a keychain item. Codex on macOS uses the file store (the page writes
`cli_auth_credentials_store = "file"` for its logins) and is contained like on Linux.

## Not covered

- Session home on (`docs/SESSION-HOME.md`): Omnigent conversations run with the user's real HOME, so the page's
  switch does not reach them; the page does not say so yet.
- `litellm.env` exporting `ANTHROPIC_AUTH_TOKEN` shows the page's generic "extra environment variable" warning.
- Uninstalling keeps `$PI_AGENT_DATA_DIR/ai-accounts` with the data folder.

## Tests

`node --test tests/ai-accounts.test.mjs` (the 18 shared tests) `tests/ai-accounts-disabled.test.mjs`
`tests/ai-accounts-contain.test.mjs` `tests/ai-accounts-keychain.test.mjs` `tests/ai-accounts-native.test.mjs`;
with a built Pi Web: `PIWEB_TREE=… node --test tests/ai-accounts-piweb-live.mjs` and, with Playwright and Chromium,
`tests/ai-accounts-piweb-browser.mjs`. CI: `deployment-ci` job `ai-accounts`, and the macOS installer workflow.
