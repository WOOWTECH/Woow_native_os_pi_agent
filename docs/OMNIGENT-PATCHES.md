# The kit's patches to Omnigent

The Omnigent host that Pi Agent runs comes from the Omnigent that the Pi Omnigent plugin installs under
`$PI_AGENT_HOME/data/omnigent-plugin/uv/tools/omnigent`. Where that release lacks something the kit needs, the kit
changes the installed files with a small standalone patch. This page is the one place that lists the patches, says
when they run, what every patch has to promise, and how to add the next one.

Nobody has read or reviewed this page or the code it describes; it was written and checked by AI. What was run is
in [TESTING.md](TESTING.md); what was not is listed under "Not done" below.

## The patches

They are applied top to bottom. The list lives in one place, the table `PATCHES` of
`rootfs/bin/omnigent-apply-patches.py`; `omnigent-apply-patches.py --list` prints it.

| patch (`rootfs/bin/`) | Omnigent releases | what it adds | host-loaded | `--check` |
|---|---|---|---|---|
| `omnigent-model-options-patch.py` | 0.16.0 | Pi's model picker asks `pi --list-models`, so the models a gateway declares in `models.json` appear ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 21) | no | no |
| `omnigent-agy-onboarding-patch.py` | 0.16.0, 0.23.0, 0.24.0 | an unfinished agy first run no longer stops every Antigravity conversation at agy's wizard (section 24) | no | yes |
| `omnigent-agy-model-switch-patch.py` | 0.23.0 | the host lists agy's models and switches an Antigravity conversation's model (below) | yes | yes |

*Host-loaded* says whether a running Omnigent host or runner has the changed files loaded. It matters in one place,
"A running host" below. *`--check`* says whether the patch can report what it would do without writing; the step does
not run a patch without it in `--check` mode.

## When they are applied

Everything goes through one step, `omnigent-apply-patches.py`. It is run by the omnigent tool's own interpreter
(`<tool>/bin/python omnigent-apply-patches.py --tool-dir <tool>`; standard library only, because on a Mac without the
Command Line Tools `/usr/bin/python3` is an installer stub and this runs at every start), from two places, and nothing
else knows the list of patches:

* `pi-web-start.sh`, at every service start, between `# omnigent-patches: begin` and `end`. Nothing runs while the
  plugin has not installed Omnigent yet, or when the step is not installed.
* the plugin hook, `omnigent-plugin-model-options-hook-patch.mjs`, which edits the plugin's `src/installer.mjs` so that
  the plugin runs the step right after its own `uv tool install` of Omnigent, before it looks at the result and so
  before anything can start a host from it. It passes `--running-host ignore` (the venv is new, whatever host ran from
  the old one is not running from these files). The hook is applied by `fetch`, `wire` and at every start. A plugin tree
  that an older hook has patched keeps the older text until `fetch` unpacks the plugin again, which every full install
  does; `install.sh wire` alone does not replace it, and then the start script's call is the only one that applies the
  newer patches.

`install.sh` (stage `wire`) only puts the files in place: the patches and the step are installed in one loop, before
`pi-web-rotate-preview.mjs` and `pi-web-start.sh`, so that an install that stops half way never leaves a start script
that calls a step that is not there. It patches nothing itself; the Omnigent that a host runs is the one the plugin installs.

The step never fails the service. A patch that is missing, fails, hangs (25 s each, 90 s in all) or is skipped is
reported on stdout and the next one runs; the exit status is 0, except with `--strict` (a build: any such problem is
exit 1, and `--strict` is also handed to the patches). A patch's own lines are passed on unchanged with its
`[omnigent-...-patch]` prefix; the step adds `[omnigent-apply-patches]` lines only for what it did itself.

```
omnigent-apply-patches.py [--tool-dir DIR ...] [--site-packages DIR] [--expected-version V ...]
                          [--check] [--strict] [--running-host {check,ignore}] [--list]
                          [--patch-timeout SECONDS] [--total-timeout SECONDS]
```

The options up to `--strict` are handed on to every patch as they are.

### A running host

A running host keeps the modules it loaded, and Omnigent's runner zygote fingerprints every `*.py` of the package when
it starts: changing the files under a running host makes the zygote refuse its next fork and the host launches every
later runner by direct spawn (section 24, "A host that is already running does not need a restart, but it gets slower to
start conversations"). For the onboarding patch that cost is accepted, because the patch takes effect at once in the
per-session processes. A *host-loaded* patch gets nothing from being written under a running host, so the step does
not write it there:

* it looks for other processes whose interpreter or script is inside the tool directory (on Linux from `/proc`, where
  only the first two words of a command line count; elsewhere from `ps`, where the whole line counts; only the pids are
  kept and printed);
* if there are some, it runs the patch with `--check`; when that says "needs the patch" it is **not applied** and the
  step says so, naming the pid, and counts it as a problem for `--strict`; when there is nothing to write the answer
  of `--check` is simply shown;
* the patch is applied at the next Pi Web start after the host has been stopped. On Linux a Pi Web restart stops the
  host with it (the host runs inside Pi Web's cgroup). On macOS the host survives a Pi Web restart, so stop it first:
  `omnigent host stop` (section 5), then restart Pi Web. It stops every conversation that host is running.

`--running-host ignore` skips the look (the plugin hook uses it); `--check` and `--site-packages` never look. If the
platform gives no way to tell, the patch is run.

There is no lock. Two runs at once (the hook and the start script) cannot corrupt anything, because every patch writes
atomically and every intermediate state imports; a run that loses a race can only leave a piece for the next run.

## What a patch has to promise

A patch is one standalone file in `rootfs/bin/`, written with the Python standard library only, run as
`python -I <file> <arguments>`. It must:

1. take `--tool-dir DIR` (repeatable; its own default roots come after; when `PI_AGENT_HOME` is set only roots under it
   are eligible), `--site-packages DIR` (directly, bypasses that guard; tests and build time), `--expected-version V`
   (repeatable), `--check` (write nothing, and say "needs the patch" when it would write) and `--strict`;
2. be version-gated and say so when it skips another release;
3. be anchored: change a file only when it is exactly the file that was read (SHA-256 or exact text) and parse the
   result;
4. be idempotent: a second run writes nothing and says "already patched";
5. be all or nothing: check everything before the first write; write each file atomically (a unique temporary file in
   the same directory, then a rename: never through a hard link into uv's cache), in an order in which every
   intermediate state imports; keep the pristine file as `<name>.orig`, created exclusively;
6. step aside by itself once the release has the feature (the gate and the anchors do it);
7. exit 0 when it does not apply (other release, no Omnigent yet, refused, already patched) with one line that starts
   with its own `[<file name without .py>]` prefix, non-zero only with `--strict`; need no network, no login, no host,
   and no more than a few seconds.

`tests/omnigent-apply-patches.sh` checks every row of the table against these points (the options, the prefix, the
exits, `--check` writing nothing, a second run changing nothing), so a patch that is added is held to them without
editing the test.

### Adding the next patch

1. Put it in `rootfs/bin/` and give it an offline test (`tests/<name>.sh`) on the release's own files.
2. Add one row to `PATCHES` in `omnigent-apply-patches.py`: file name, host-loaded, has `--check`, what it is for. If two
   patches change the same file, make them give the same bytes in either order and pin that in a test, as
   `tests/omnigent-agy-model-switch-patch.sh` does for `bridge.py`. A patch that depends on another is listed after it.
3. Add the file name to the `for f in ...` list of `stage_wire` in `install.sh`, before `pi-web-rotate-preview.mjs`.
   `tests/omnigent-apply-patches.sh` fails when a row is missing there or comes after the start script.
4. Add the test to `.github/workflows/deployment-ci.yml` and describe the patch here.

Neither `pi-web-start.sh` nor the plugin hook has to change; `tests/omnigent-apply-patches.sh` fails if either names a
patch.

## The Antigravity model switch (`omnigent-agy-model-switch-patch.py`)

**What is missing upstream.** Omnigent 0.23.0 starts an Antigravity conversation with the model chosen on the page
(`agy --model <id>`), but afterwards neither the host nor the conversation's runner can list agy's models or change
them: the host answers "model options are unsupported for harness 'antigravity-native'" and a model change is not
forwarded to agy. Omnigent 0.26.0 does not have it either (read in the package), and the page that ships in the 0.23.0
and 0.26.0 packages has no model menu for Antigravity at all. A server that offers one (omnigent.woowtech.io does)
carries its own page and server routes.

**What it adds, on the host side only.**

| file of the Omnigent package | change |
|---|---|
| `harnesses/antigravity_native/models.py` (new) | runs `agy models` (one `<id><TAB><display name>` per line), strips escape codes, skips rows without a tab, with an invalid id or with control characters, keeps the first of duplicates, caches for 60 s (failures are not cached) |
| `harnesses/antigravity_native/bridge.py` | `inject_model_command`, inserted before `send_interaction_keys_via_tui` |
| `runner/native_controls.py`, `runner/app.py` | a `model_change` for an `antigravity-native` conversation selects the model in agy |
| `runner/model_option_routes.py` | `GET /v1/sessions/{id}/antigravity-model-options`, and the same list through the generic route |
| `host/connect.py` | the host's model-options answer for `antigravity-native` |

`inject_model_command` types `/model <id>` into agy's terminal and presses Enter only when it is safe, in this order:

1. while agy is working ("esc to cancel" on the screen) it refuses: "Wait until Antigravity is idle before changing its model.";
2. with text in agy's input box it refuses and leaves the text alone: "Clear the text in the Antigravity terminal's input box
   before changing its model." (agy hides its idle footer while the box holds text, so the draft has to be looked for
   before the idle footer);
3. without agy's idle footer it refuses as in 1;
4. it types the command, waits for agy's own model list to show the requested row with "enter Select" and nothing but
   the command in the box, and only then presses Enter; otherwise "Antigravity did not show the requested model choice;
   no command was submitted.";
5. it accepts the change only when agy answers "Model set to <name>" **or "Model already set to <name>"** (choosing the
   model that is already selected) with one more such line than before, agy idle and the box empty; otherwise
   "Antigravity did not confirm the requested model switch.".

The model id must match `[A-Za-z0-9][A-Za-z0-9._:/-]*` and the display name must be non-empty without control
characters; anything else is refused before tmux is touched.

**Guards.** Only 0.23.0 is patched (the version comes from the one `omnigent-<version>.dist-info`); the four files
other than `bridge.py` only when their SHA-256 is that of the release's own file, and the result must have the recorded
SHA-256; `bridge.py` gets the function at one exact anchor (exactly once), every name the function uses must exist in
the file, and the result must parse. A file that is neither the release's own nor this patch's result stops the whole
patch ("not patched: ... -- leaving every file alone"). The files are written models.py, bridge.py,
native_controls.py, model_option_routes.py, connect.py, app.py.

| file (0.23.0) | release's own SHA-256 | patched SHA-256 |
|---|---|---|
| `runner/native_controls.py` | `3c103ab5861bf4ea27589920f163431e774415ad8ad835b00674d3f2c85a7428` | `a3ec9ffa75637d490596fe30ca40032c16f78dcd305fc45f3ee9e081459dd4b1` |
| `runner/model_option_routes.py` | `20e81f8b15ac1f8113320f26d0caa167cb81d94d35444eb3f31875c652712180` | `64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972` |
| `host/connect.py` | `ddb95f53389f934a0da8864e726336fe4dbf305c32c16cc6f15e548b7b64e6e5` | `cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c` |
| `runner/app.py` | `17ee2990872e90ddcab355899018aacc20a0a23b7cf85d6382638ac9d9148871` | `93ff11daf58d3e48aca97a3df5b3e8a32b4be79d81ae3d5a849f96027c61f6ce` |
| `harnesses/antigravity_native/models.py` | (new file) | `b27d0ddbdca6008f5790bb31acb5fb516231e0dcb7f0c55b678fb58c6b9332f2` |
| `harnesses/antigravity_native/bridge.py` | `44995e47f0e39b4a83249cf9ab3c99c553d1eaea9add67e381c4aa162c41bd54` | `1bdf3b0116969269386a17366acad63aba6f908036c195680d18a5a716fe5f2e` (this patch alone), `f7d2658274680fb3ee26e9cf10dcc2d673d0d144cb6f469f07cde3f1e67effb9` (with the onboarding patch, in either order) |

**Together with the onboarding patch.** Both change `bridge.py`. The onboarding patch adds a helper and changes one
condition in `_seed_isolated_agy_onboarding_marker`; this patch inserts a function before `send_interaction_keys_via_tui`.
Neither touches the other's text, the two give identical bytes in either order, and `bridge.py.orig` is the release's own
file either way. `tests/omnigent-agy-model-switch-patch.sh`
pins that (section C) on the complete 0.23.0 `bridge.py`.

**What was checked.** The code was written for Omnigent 0.23.0 on 2026-12-05 and corrected on 2026-12-17: a draft in
agy's input box used to be reported as "busy" (point 2 above), and choosing the model that was already selected was
reported as a failure although agy had answered "Model already set to ..." (point 5). Tried by hand with agy 1.5.25 on
a 0.23.0 test server through the server's own call for a model change (`PATCH /v1/sessions/<id>` with
`model_override`): switching to another model, the same model again, a draft in the input box (refused, draft untouched,
then switching after it was cleared), a model that is not in the list, and the next message, which was delivered and
recorded on the new model. The tests in the kit run `inject_model_command` against a fake tmux with synthetic screens
and `models.py` against a fake `agy models`, and show that the text of 2026-12-05 fails the scenarios of the two
corrections.

**Not done.** Tried with a host installed by this kit: no. Other agy versions: no. The web page: no Omnigent page has a
model menu for Antigravity in the packages read, so the list and the switch are reachable only through a server that
adds its own page and routes (the model-options route and `PATCH /v1/sessions/<id>`), not through the page that ships.
Releases other than 0.23.0: the patch skips them; a release with different files needs new fixtures, new hashes and a
new read of the code.

## The fixtures

`tests/fixtures/omnigent-0.23.0/` holds five files of the Omnigent 0.23.0 wheel, byte for byte (the files the model-switch
patch checks or changes), so that CI needs no network and no Omnigent install: `omnigent/harnesses/antigravity_native/bridge.py`,
`omnigent/host/connect.py`, `omnigent/runner/app.py`, `omnigent/runner/model_option_routes.py`,
`omnigent/runner/native_controls.py`. `SHA256SUMS` lists their hashes and `PROVENANCE.txt` names the wheel (URL, SHA-256,
the RECORD digests of the five files). Omnigent is Apache-2.0 ("Copyright (2026) Databricks, Inc."); the wheel's `LICENSE`
and `NOTICE` sit next to the files, unchanged. `.gitattributes` marks the directory `-text -diff`, so no line-ending
conversion can change a byte. Do not edit them: the tests compare them with the recorded hashes and with the wheel's
RECORD.

## Tests

| test (all in CI, offline) | what it covers |
|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` | the fixtures and the patch's tables · the apply (six files, `.orig`, modes, hard links, `--check`, idempotence) · both application orders with the onboarding patch · every guard (changed files, foreign `models.py`, another `inject_model_command`, anchor, missing helper, other versions) · write failures and planted names · concurrent runs · the scope guard · `inject_model_command` and `models.py` behaviour. With `PA_TEST_OMNIGENT_PYTHON` (a python that has Omnigent 0.23.0): the patched real package imports and the same scenarios run on the real module (skipped in CI) |
| `tests/omnigent-apply-patches.sh` | the table and the contract of every row · the step with fake patches (order, arguments, failures, hangs, timeouts, `--strict`) · a running host (deferral, `--running-host ignore`, the step is not mistaken for a host, the `ps` branch) · the real patches through the step · the wiring (start script, hook, `install.sh`) |
| `tests/omnigent-agy-onboarding-patch.sh` | the onboarding patch, now also on 0.23.0 (its function text is the same as 0.16.0's) |
| `tests/model-options-hook.sh`, `tests/native-maintenance-consumers.test.py` | the plugin hook runs the one step, and a step that fails or is missing does not stop the install |
