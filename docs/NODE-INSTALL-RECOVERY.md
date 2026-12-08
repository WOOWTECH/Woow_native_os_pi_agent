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
The global-tool scan runs again just before the old prefix is moved. It does not
prevent a non-cooperating process from writing during or after that scan: stop
other software that modifies the scoped Node prefix before updating it. The
installer lock only coordinates installers that honor it.

Activation and rollback require a filesystem-supported atomic no-replace rename.
Linux uses Python 3 and `renameat2(RENAME_NOREPLACE)`; macOS uses system Ruby
with Fiddle and `renamex_np(RENAME_EXCL)` without invoking the Xcode Python stub.
The installer probes the operation before moving the existing prefix. If the
runtime, native symbol or filesystem does not support it, it stops; it never falls
back to ordinary `mv`. A conflicting destination is retained for inspection, and
the old prefix and installation lock remain in place when rollback cannot proceed.

If `.node-previous` already exists and another replacement is needed, the
installer stops rather than overwriting it. An operator must inspect and preserve
its contents elsewhere before a later replacement. A normal rerun using the
matching Node receipt remains possible without moving the retained prefix.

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
