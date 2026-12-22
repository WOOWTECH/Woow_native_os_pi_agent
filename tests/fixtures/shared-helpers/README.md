Installed helper bytes of earlier Native releases, used by
tests/shared-release.test.mjs as the starting state of `wire`. The test checks
each file's sha256 before use. Never run; copied from the release tags:

- v0.2.0, v0.2.7: rootfs/bin/pi-agent-share-state.mjs (no shared-session helper yet)
- v0.2.21: both helpers, the stock bytes shipped from v0.2.8 to v0.2.21
