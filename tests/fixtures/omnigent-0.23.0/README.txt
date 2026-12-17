Fixtures for tests/omnigent-agy-rpc-port-patch.sh and tests/omnigent-agy-instructions-patch.sh
===============================================================================================

Two sets of the same release live in this directory, side by side, because two groups of tests were written
against them separately (merged for 0.2.19):
  - the FLAT set described here (rpc.py, bridge.py, harness_plugins.py, orchestration.py, app.py, resource_routes.py
    in this directory itself; manifest SHA256SUMS.flat), read by the rpc-port and instructions tests, and
  - the NESTED set under omnigent/ (the wheel's own layout; manifest SHA256SUMS; PROVENANCE.txt), read by the
    model-switch, onboarding and step tests.
bridge.py and app.py exist in both and are the same bytes (the wheel's), and tests/omnigent-patch-composition.sh
fails if the two copies ever differ. Do not edit any of them.

What the flat set is
  rpc.py, bridge.py, harness_plugins.py, orchestration.py, app.py, resource_routes.py are VERBATIM copies of six
  source files of the Omnigent 0.23.0 wheel (PyPI package "omnigent", Databricks, Inc., Apache License 2.0; the
  wheel's own LICENSE and NOTICE are in this directory). They are unmodified: SHA256SUMS.flat holds their SHA-256 and the
  tests check it before anything else. Each is the exact input that rootfs/bin/omnigent-agy-rpc-port-patch.py and
  rootfs/bin/omnigent-agy-instructions-patch.py pin (PRISTINE_SHA256 and the SHA-256 tables in those scripts).

  They are test inputs only: nothing installs them, nothing imports them but the tests (which load them from a temporary
  copy, with stand-ins for psutil and httpx), and they are not part of the product.

  Source of the copies: the wheel omnigent-0.23.0-py3-none-any.whl downloaded from PyPI for the 0.2.19 research,
  SHA-256 fa26686ae8e63339de129ba2b8219e99b25809b18b1be29b0e12c7606ad728dd, members
    omnigent/harnesses/antigravity_native/rpc.py            -> rpc.py
    omnigent/harnesses/antigravity_native/bridge.py         -> bridge.py
    omnigent/harness_plugins.py                             -> harness_plugins.py
    omnigent/runner/native/orchestration.py                 -> orchestration.py
    omnigent/runner/app.py                                  -> app.py
    omnigent/runner/resource_routes.py                      -> resource_routes.py
  (rpc.py is byte-identical in Omnigent 0.24.0.)

The two diffs
  app.py.model-switch.diff
      The runner/app.py part of omnigent-agy-model-switch-patch.py (pristine app.py -> 93ff11da..., the "model-switch
      state"). The instructions patch also changes runner/app.py and accepts both states; the test applies this diff to
      build the second one. If that patch changes its app.py result, this file and the SHA-256 table in
      omnigent-agy-instructions-patch.py have to follow.
  app.py.model-switch.after-instructions.diff
      The same change, regenerated against the app.py that omnigent-agy-instructions-patch.py leaves (c0cce42f... ->
      eef84a68...). The model-switch patch applies diffs by line number, so it cannot take the first one once the
      instructions patch has run. With this diff as a second accepted state (c0cce42f... -> eef84a68...) and
      eef84a68... recognised as "already patched", the order would not matter, and the patch would stop reporting
      app.py as unknown on every start after the instructions patch has run. (Checked: this diff applies with that
      patch's own apply_diff and gives eef84a68....)

Updating for a new Omnigent release
  Put the new originals here, update SHA256SUMS.flat, the pinned SHA-256 values and expected versions in the two patch
  scripts, and read the new code before trusting a patch against it: the hashes only say the file is the one that was read.
