# Integration and acceptance authority notes

Notes from the work on 0.2.18, which started from 0.2.17 (`af668607`) and vendors the coordinated shared runtime.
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
All 43 archive file bytes were compared with the named source commit. The
macOS package payload check takes its version from `lib/pins.sh`. Candidate
mode of `tests/antigravity-session.test.mjs` exercises that archive and the
real installed Pi SDK with isolated HOME/data and the Omnigent 0.16.0 bridge;
the package dependencies were installed from its shrinkwrap in a private temporary directory with npm lifecycle scripts disabled.

The installer-input, controller, freeze and handoff locks cover this source
composition; their source-plan is evidence of matching bytes, not execution or
independent approval. The owned Ubuntu/WSL2 driver explicitly selects only
`node fetch piweb clis shared paseo omnigent wire`. It does not select the new
`antigravity` stage and therefore does not download or run Google agy, test
its wrapper, Google login, native Omnigent Antigravity session, or stage-level
rollback. A full default install can download an approximately 104 MiB
compressed/304 MiB expanded Linux x64 agy archive in addition to existing
network inputs. That is outside this authority; add separate preflight,
size/time/network limits, artifact confinement and acceptance tests before
expanding its stages. Existing source limits (128 rows, 4 MiB per file, 16 MiB
total), candidate archive limits (128 members, 4 MiB expanded), and Pi Web
artifact limits are not enlarged here. The 0.1.7 candidate contains 43 regular
files totalling 262176 bytes. Changed package metadata also invalidates old
Pi Web artifact manifests: build an artifact for this candidate rather than
reusing one pinned to shared-runtime 0.1.6.

Freeze, handoff and controller records are recomposed in D → F → H → L order.
Who reviewed the source, and on what basis it was released, is recorded in
[OWNED-DRAFT-AUTHORITY-REVIEW.md](OWNED-DRAFT-AUTHORITY-REVIEW.md); historical
receipts do not attest this composition.

`src/native-maintenance/source-lock.json` is not in this repository: it is a
member of the vendored Omnigent plugin archive, and its member digest is pinned
in `owned-native-acceptance.lock.json`. It binds the 0.16.0 native-maintenance
bridge overlay, not this wrapper. If the Omnigent archive or overlay changes,
review its before/after hashes and bytes in the plugin project first, rebuild the
candidate, then refresh the plugin member records, plugin digest, and all outer
authority references. This installer-only wrapper does not require an Omnigent
Python overlay change.
