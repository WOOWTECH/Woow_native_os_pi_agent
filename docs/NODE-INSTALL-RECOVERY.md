# Scoped Node replacement and recovery

The installer verifies the pinned Node archive before extracting or executing it.
For an existing installation without a matching receipt, it retains the whole
previous prefix at `$PI_AGENT_HOME/.node-previous/node` before activation. This
includes user-installed global packages and other files. Those files are retained
for inspection; they are not automatically copied into the new prefix. A matching
receipt checks the Node binary only; it does not validate npm or other files.
The installer warns that tools in the retained prefix are not available through
the new prefix or PATH. Before replacement it refuses recognizable extra global
commands or packages and symlinked prefix layouts, so the operator can inspect
them while the existing tools remain active. This check cannot identify every
customization, including modifications to files with standard Node package names.

If `.node-previous` already exists and another replacement is needed, the
installer stops rather than overwriting it. An operator must inspect and preserve
its contents elsewhere before a later replacement. A normal rerun using the
matching Node receipt remains possible without moving the retained prefix.

An interrupted installer can leave `.node-install.lock`, `.node-previous`, or a
`.node-stage.*` directory. The lock deliberately blocks automatic retries,
including after an uncatchable termination. A failed rollback also retains the
lock. Confirm no installer is running, inspect the active `node` directory and
all retained directories, and preserve their contents before resolving the lock.
If activation never completed, the previous prefix may need to be restored from
`.node-previous/node`; do not overwrite an existing active prefix. Older installer
versions may instead have retained the prefix at `.node-stage.*/previous`; the
installer refuses to proceed while such a directory exists, even if the lock has
been removed. Do not remove a lock merely because it is present: verify the
installation and backup state first.
