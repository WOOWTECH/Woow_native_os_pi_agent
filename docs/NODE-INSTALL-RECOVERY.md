# Scoped Node replacement and recovery

The installer verifies the pinned Node archive before extracting or executing it,
and records the verified binary in a receipt, `node/.pi-agent-node-receipt`. With a
matching receipt the node stage has nothing to do. The receipt checks the Node
binary only; it does not validate npm or other files.

## What an update does

| The scoped Node folder (`$PI_AGENT_HOME/node`) | What happens |
| --- | --- |
| only Node's own files, but no matching receipt (installed by 0.2.17 or earlier, or another Node version) | replaced by the verified copy; the old folder is kept at `.node-previous/node` |
| no receipt, the pinned version, and other things in it | **kept in use**, with a warning that it was not verified and a list of those things |
| another Node version, or a receipt that no longer matches, and other things in it | the installer stops, lists them and changes nothing |

"Other things" are commands in `node/bin` besides `node`, `npm`, `npx` and
`corepack`, packages in `node/lib/node_modules` besides `npm` and `corepack`, and
links in place of those folders. They come from `npm install -g`, `corepack enable`
or an old self-update of Claude Code, because this Node is first on the agents'
PATH. Pi Agent's own Claude Code and Codex run from `$PI_AGENT_HOME/clis`, so it
does not need them there. To continue, or to get the verified copy later:

```sh
cd ~/.local/share/pi-agent && mkdir -p node-extra/bin node-extra/node_modules
mv node/bin/<command> node-extra/bin/                          # each command the installer listed
mv node/lib/node_modules/<package> node-extra/node_modules/    # each package it listed
```

then run `./install.sh node` (or the whole installer) again, and install the tools
you still want with another Node.

**The kept folder, `.node-previous`, takes about 200 MB and is not used.** Its files
are not copied into the new prefix and are not on PATH. The next Node update stops
while it is there. When Pi Agent works and nothing of yours is in it:

```sh
rm -rf ~/.local/share/pi-agent/.node-previous
```

The check for other things cannot identify every customization, such as changes to
files with standard Node package names. It runs again just before the old prefix is
moved. It does not prevent a non-cooperating process from writing during or after
that: stop other software that modifies the scoped Node prefix before updating it.
The installer lock only coordinates installers that honor it.

## Atomic replacement, locks and interrupted installs

Activation and rollback require a filesystem-supported atomic no-replace rename.
Linux uses Python 3 and `renameat2(RENAME_NOREPLACE)`; macOS uses system Ruby
with Fiddle and `renamex_np(RENAME_EXCL)` without invoking the Xcode Python stub.
The installer probes the operation before moving the existing prefix. If the
runtime, native symbol or filesystem does not support it, it stops; it never falls
back to ordinary `mv`. A conflicting destination is retained for inspection, and
the old prefix and installation lock remain in place when rollback cannot proceed.

If `.node-previous` already exists and another replacement is needed, the
installer stops rather than overwriting it. Keep what you need from it elsewhere
and delete it (above). A normal rerun using the matching Node receipt remains
possible without moving the retained prefix.

An interrupted installer can leave `.node-install.lock`, `.node-previous`, or a
`.node-stage.*` directory. The lock deliberately blocks automatic retries,
including after an uncatchable termination. A failed rollback also retains the
lock. A killed installer can leave its rename helper and the helper's Python or
Ruby backend running or reparented; a rename can therefore finish after the
installer disappears. Before moving data or resolving the lock, confirm that no
installer, `node-rename-noreplace.sh` helper, or associated Python/Ruby backend
is still running. Check the helper arguments and relevant source/destination
paths as well as parent processes: an orphan may no longer have the installer as
its parent. If their status cannot be established, leave the lock and retained
data in place. Once every such process has exited, inspect the active `node`
directory and all retained directories again, and preserve their contents before
resolving the lock.
If activation never completed, the previous prefix may need to be restored from
`.node-previous/node`; do not overwrite an existing active prefix. Older installer
versions may instead have retained the prefix at `.node-stage.*/previous`; the
installer refuses to proceed while such a directory exists, even if the lock has
been removed. Do not remove a lock merely because it is present: verify the
installation and backup state first.
