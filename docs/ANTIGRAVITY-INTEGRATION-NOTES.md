# Integration and acceptance authority notes

This branch starts at `af668607` and vendors the coordinated shared-runtime candidate.
The wrapper imports `seedDistribution(loc)` and
`syncAntigravity({loc, geminiDir, cwd, remove})` from that package; it does not
apply the optional Omnigent Python patch. Do not use both integration paths
without a single-writer design. The shared API must preserve `omnigent` and
unowned MCP entries, use a locked ownership receipt, respect disable/removal,
avoid writing through symlinks, and expose globally resolved skills. Its bridge
must use the scoped Node and canonical Pi data without inheriting a filtered
PATH. Global synchronization happens before Omnigent session synchronization.
A non-cooperating writer can still race a read/check/rename; the API's lock
serializes participating writers, not arbitrary external editors.

The integrated shared-runtime candidate is `0.1.7-antigravity.0` from
commit `d82f9ec`, SHA-256
`7a4e17b9c4955b03e3c7af8c2cab5446b1dac86a245e90acf1d161aceccfa08e`.
The macOS package payload check takes the version from `lib/pins.sh`.
The existing owned acceptance authority is intentionally not re-authorized here.
`tests/owned-native-acceptance.lock.json` binds bytes, modes and git blobs of
`install.sh`, `lib/pins.sh`, all staged `rootfs/bin` inputs and the shared
candidate; this change invalidates its source plan. The driver in
`tests/owned_native_acceptance.py` also pins `SOURCE_LOCK_SHA`, `SHARED_SHA`, the
candidate filename, `INSTALL_STAGES` and bounded source/package checks. A
reviewed composition must add the two new rootfs files, update changed file
bytes/modes/SHA-256/gitBlob, candidate path/digest and shared hash, recompute
`SOURCE_LOCK_SHA`, and separately review whether the fixed stage list and
network/custody limits should cover the new ~100 MiB archive. Re-run `source-plan`
and the ownership/custody tests only after that review; never rewrite hashes to
make an old authorization silently cover new behavior. Any external controller's
source authority and handoff hashes must also be reissued for the new inputs.

`src/native-maintenance/source-lock.json` is not in this repository: it is a
member of the vendored Omnigent plugin archive, and its member digest is pinned
in `owned-native-acceptance.lock.json`. It binds the 0.16.0 native-maintenance
bridge overlay, not this wrapper. If the Omnigent archive or overlay changes,
review its before/after hashes and bytes in the plugin project first, rebuild the
candidate, then refresh the plugin member records, plugin digest, and all outer
authority references. This installer-only wrapper does not require an Omnigent
Python overlay change.
