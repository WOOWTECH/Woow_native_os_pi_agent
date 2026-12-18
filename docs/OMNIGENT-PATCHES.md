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
| `omnigent-model-options-patch.py` | 0.16.0, 0.23.0 | Pi's model picker asks `pi --list-models`, so the models a gateway declares in `models.json` appear: on 0.16.0 whenever the picker would be empty, on 0.23.0 only for the providers that upstream still skips ([OPERATIONS-GOTCHAS.md](OPERATIONS-GOTCHAS.md) section 21) | no | yes |
| `omnigent-agy-onboarding-patch.py` | 0.16.0, 0.23.0, 0.24.0 | an unfinished agy first run no longer stops every Antigravity conversation at agy's wizard (section 24) | no | yes |
| `omnigent-agy-model-switch-patch.py` | 0.23.0 | the host lists agy's models and switches an Antigravity conversation's model (below) | yes | yes |
| `omnigent-agy-rpc-port-patch.py` | 0.23.0 | an Antigravity conversation finds the port of its own agy: the scan of every loopback listener no longer runs on an ordinary start, probes the likeliest listeners first and stops after 8 s (below) | yes | yes |
| `omnigent-agy-instructions-patch.py` | 0.23.0 | an agent's instructions reach agy, as an always-on rule file in the conversation's own agy home, which is what 0.24.0 does (below) | yes | yes |

*Host-loaded* says whether a running Omnigent host or runner has the changed files loaded. It matters in one place,
"A running host" below. The model-switch patch changes `host/connect.py`, which the host itself has loaded. The rpc-port and
instructions patches change files that only the runner side imports (`rpc.py`; `runner/app.py`, `harness_plugins.py`,
`resource_routes.py`, `runner/native/orchestration.py`), but those are the files that the runner zygote preloads and
fingerprints, and both patches say in their own header that they are to be written before the host starts, so they are marked the
same way. The onboarding and model-options patches change code that runs in per-session processes and are not. *`--check`* says whether the patch can report what it would do without writing; the step does
not run a patch without it in `--check` mode. All five have it (the model-options patch did not until 0.2.19; it reports "needs the patch" for a pristine file of a release it knows,
or "would be converged to the current edition" for a file that an earlier edition of the script patched, and writes nothing).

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

`--running-host ignore` skips the look (the plugin hook uses it); `--check` and `--site-packages` never look.

**When the look gives no answer, the Omnigent counts as running.** That is the rule of the plugin's own `toolInUse`
(unknown is in use), and the step used to do the opposite: where it could not tell, it wrote the patch. It cannot tell when
there is no `/proc` and no working `ps`; when `/proc` cannot be listed or does not list the step's own process (another
process namespace); and when `ps` is not found, exits non-zero, hangs (15 s), or prints a list that does not contain the
step's own process. A list that leaves out the asker could leave out the host as well, and an empty list from it would
have read "no host". In that state a *host-loaded* patch that would write is run with `--check`, **not applied**, and the
step prints one line for it ("cannot tell whether Omnigent is running from this install ... treated as running"), counts
it as a problem for `--strict`, and leaves it for a start where the list can be read. A patch that has nothing to write is
shown as "already patched", and the patches that are not host-loaded run as always.

This cannot keep the patches away for ever on a normal Mac: macOS has no `/proc`, and `ps` is looked for by its absolute
path first (`/bin/ps`, `/usr/bin/ps`, then the `PATH`), so a launchd `PATH` without those directories does not hide it.
Where nothing can tell (no `/proc` and no `ps`, or a restricted container), there are two ways in: the plugin hook,
which runs the step with `--running-host ignore` right after its own `uv tool install` (a venv that was just built has no
host running from it), and `omnigent-apply-patches.py --running-host ignore` by hand once the host has been stopped.
The kit's and the plugin's looks are not the same code and differ in detail: the kit's reads the first two words of a
command line (the whole line from `ps`), the plugin's reads `argv[0]` and exempts its own helper scripts. A host that was
started by the tool's own interpreter (`<tool>/bin/python`) is found by both; a process of another shape (a system
python running a script from the tool directory) may count for one and not the other. That was not compared on a Mac.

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
   `tests/omnigent-agy-model-switch-patch.sh` does for `bridge.py`; where either of them gates the file by its SHA-256, each has
   to know the other's results ("Patches that change the same file" below), and `tests/omnigent-patch-composition.sh` gets the
   new patch. A patch that depends on another is listed after it.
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
| `harnesses/antigravity_native/models.py` (new) | runs `agy models` (one `<id><TAB><display name>` per line), strips escape codes, skips rows without a tab, with an invalid id or with control characters, keeps the first of duplicates. A process keeps **one catalog for 300 s** (a failure is never cached), starts **one run of `agy models`** for any number of callers that ask while it runs, and lets a caller that is short of time stop waiting, with an error that says so, while the run goes on and fills the cache ("The catalog", below) |
| `harnesses/antigravity_native/bridge.py` | `inject_model_command`, inserted before `send_interaction_keys_via_tui` (one function; its helpers are nested in it) |
| `runner/native_controls.py`, `runner/app.py` | a `model_change` for an `antigravity-native` conversation selects the model in agy, within one deadline of 14 s ("Time", below); the answer does not wait for the server to be told the model; two changes of one conversation never run at once, and none starts while a message of Omnigent is being delivered to the terminal or waits for agy to turn idle (409, below); labels of the session that the server did not give are an answer of their own ("the server did not answer", at once, nothing typed), not a guess at the terminal; the handler returns the reason, status and code of a refusal (below) |
| `runner/model_option_routes.py` | `GET /v1/sessions/{id}/antigravity-model-options`, and the same list through the generic route |
| `host/connect.py` | the host's model-options answer for `antigravity-native` |

`inject_model_command` types `/model <id>` into agy's terminal and presses Enter only when it is safe. Every refusal
before the typing leaves the terminal exactly as it was. In order (the limits named are those of a call without a
deadline; the runner gives it one, and each wait is then also cut to the time that is left, see "Time" below):

1. **The terminal.** The tmux target must be advertised (the wait is `timeout_s`, 5 s) and the pane alive ("The Antigravity
   terminal exited; restart the session.").
2. **Busy, and a terminal that is still starting.** Only agy's working marker ("esc to cancel" on the screen) means
   busy: it refuses with "Wait until Antigravity is idle before changing its model." A terminal that has just started (a
   conversation that was asleep and is woken by the pick) shows a blank pane, then its header, then the input box, and
   **its idle footer ("? for shortcuts") last**; that is not busy. With neither marker on the screen it **waits for the
   footer**, looking every 0.2 s, up to `ready_timeout_s` (10 s) and never longer than the time that the list, agy's
   answer and the taking out still need (5.5 s before the deadline: with the runner's 14 s, up to 8.5 s from the request,
   less what the model list and the labels have used). When it does not come: "Antigravity is still starting: its prompt
   was not ready after <N> s, so nothing was typed into the terminal. Try again in a moment." (503,
   `antigravity_native_not_ready`, reason `starting`). During the wait the working marker means busy at once, text in
   the box means item 3 at once, an exited terminal is "The Antigravity terminal exited; restart the session.", and
   when the deadline leaves no time to wait at all the answer is the timeout one ("Only <N> s were left ..."), not
   "still starting". The text of the morning of 2026-12-18 refused at once whenever the footer was missing, as busy (or,
   with only the header drawn, as text in the box): in the real run of that day (below) the first pick on a conversation
   that had just been woken failed three times out of three that way, because the runner looked 0.1 to 0.25 s after
   agy's terminal started and agy drew its footer a little over half a second after the refusal; the same pick sent
   again was accepted.
3. **Text in the box.** The input box counts as **empty** when it shows nothing, or only one of agy's own hints for its
   modes (the list below), however many rows a narrow pane wraps the hint over: the rows are joined and compared without
   whitespace, so a hint broken at a space and one broken in the middle of a word read the same. Anything else is
   somebody's text (a paste placeholder such as `[Pasted text #1 +12 lines]` included, and text that only starts like a
   hint, ends like one, or has a hint inside it). It refuses and leaves the text alone: "Clear the text in the
   Antigravity terminal's input box before changing its model." agy hides its idle footer while the box holds text, so
   the box is looked at before the footer, otherwise a draft is reported as "busy". The box is judged only once both
   of its rules, or the idle footer, are on the screen: the header of a terminal that is starting is not taken for text
   in it.
4. **The list.** It types the command and waits up to `timeout_s` (5 s, counted from the typing) until the box holds
   exactly the command, agy's list shows a row of the requested model (the row ends with the id, at a token boundary,
   and carries the display name), "enter Select" is on the screen, **and that row is the highlighted one** (the only
   row of the list marked with `>`) **or the only row of the whole list**. The list is read as **every row under the
   input box**, from the box's lower rule down to the key hint (or the footer): each row that is not blank counts, so
   a heading or a second row next to the requested one means that it is not "the only row", and a **blank row between
   two rows** is a layout that nobody has seen, so nothing is concluded from the rows (neither "only row" nor
   "highlighted") and Enter is not pressed. (The text of the morning of 2026-12-18 looked only at the rows next to the
   requested one, up to a blank row. A review probe with the four rows of the catalog, a blank row after each, the
   highlight on High and a request for Low made it take Low for "the only row" and press Enter; agy applied High. That
   was shown with the fake terminal, not with a real agy.) A list that is not under the box (the fake terminal can
   draw one above it) is accepted through the `>` marker only, never as "the only row". A row that is merely visible
   is not enough: with two rows and no marker, or another row marked, Enter is not pressed ("Antigravity's list did
   not highlight <name>, so Enter was not pressed and no command was submitted."). It never moves the highlight with
   the arrow keys. A model whose id is the start of another model's id can therefore not be switched when agy
   highlights the other row first.
5. **Enter and the answer.** After Enter it waits up to `confirm_timeout_s` (5 s, counted from Enter, so a list that
   took 4 s does not shorten the answer's wait) for a new "Model set to <name>" or "Model already set to <name>" row.
   What is new is found by comparing the answers on the screen before Enter with those after it (older ones scroll
   off the top), and the last new one decides. It succeeds only when that name **is the requested display name** (exactly,
   or followed by ":" and agy's own detail; a name that merely starts with it, or is the start of it, is another model),
   agy is idle again, and the box is empty or shows agy's hint (if agy draws its hint again after a switch, that is not
   a draft; the text of 2026-12-17 counted it as one). If agy named **another model**, it does not report success: the
   detail says which model the terminal is now on. A long name that agy wrapped over two rows is read from both rows;
   the message names the first row only.
6. **Taking out what it typed.** On every failure after the typing and before Enter, and after Enter when the command
   is still in the box (Enter was lost), it sends Home and kill-to-end (`C-a`, `C-k`, the pair Omnigent's own delivery
   clears a draft with) as two separate `send-keys`, looks again until the box is empty or shows agy's hint and no list
   is open (up to 1.5 s), sends one `Escape` only if a list is still open (Escape cancels a running turn, so it is not
   sent otherwise), and tries once more (1 s). When the box is not back to empty the detail says so and asks the person
   to clear it. After Enter with no answer and the command no longer in the box it sends nothing: the command was
   submitted and nothing of it is left to remove, and a late answer is still possible.

The model id must match `[A-Za-z0-9][A-Za-z0-9._:/-]*` and the display name must be non-empty without control
characters; anything else is refused before tmux is touched.

**The strings of agy that it relies on, and where they come from.** The four hints agy 1.5.25 draws in an empty input box:

| hint (Default mode draws none: a bare `>`) | source |
|---|---|
| `Plan mode: research & plan only (shift+tab to cycle)` | strings of the agy 1.5.25 binary |
| `Accept-edits mode: file edits auto-approved (shift+tab to cycle)` | strings of the agy 1.5.25 binary |
| `Auto mode: edits & safe commands auto-approved (shift+tab to cycle)` | strings of the agy 1.5.25 binary; a capture of an agy 1.5.24 session on a Mac (research notes of 2026-12-05, not in this repository); the kit's own earlier code and test |
| `Best-of-N mode: parallel arms, /model to pick models (shift+tab to cycle)` | strings of the agy 1.5.25 binary |

A hint of a mode that a later agy adds is recognised by its shape (a one-word mode name, `mode:`, text without
parentheses, `(shift+tab to cycle)`; the first row must start with the one-word name), and anything else is text.
The other strings: `? for shortcuts` and `esc to cancel` (the stock bridge's own markers, and captures of agy 1.5.25 from
the 0.23.0 test bed), `enter Select` (the key hint of agy's list in those captures), `Model set to <name>` and
`Model already set to <name>` (strings of the binary, and the row `  ⎿  Model set to Gemini 4 Hydrogen (Low)` in a
capture; the binary also has `Model set to <name>: <detail>`), the paste placeholder (the stock bridge's own pattern).
The captures from the test bed are not kept in the repository because they contain an account address; the
fake terminal of the tests is built from their layout and uses made-up names.

**What was assumed, not seen.** agy draws the list for `/model <id>` like the slash menu in the capture: below the input
box, the highlighted row marked with `> `, the others indented, then a blank row and the key hint; a list above the box is
accepted through its `>` marker only. The real run of 2026-12-18 (below) recognised that list and switched picks with the
text of that morning, which read the rows next to the requested one, but kept no capture of it, so it is still not seen
verbatim: the text of 2026-12-17 looked for a row anywhere on the screen that ends with the id and carries the display
name, and worked on the test bed, so such a row exists; what the list looks like around it was not recorded. **The strict
reading of this change, every row under the box, has only met the fake terminal.** If the real list has a blank row
between its rows, every pick is refused with "did not highlight" (nothing submitted, the typed text taken out). If it has
a row under the box that is neither a row of the list nor the key hint nor the footer (a heading, say), a pick is refused
whenever the requested row does not carry the `>` marker, which the text of the morning would have accepted for a list of
one row; in either case the layout would have to be read from a capture. Also not seen: **agy while it starts**: no
capture of a booting pane exists. The fake shows a blank pane, only the header, the header and one rule, and a box without
its footer; what the real run recorded is only that a pane existed with neither marker on it and that the idle footer was
on the screen 0.7 s later (it is not known whether the box was drawn in that time). **Whether agy takes `/model` typed in
the first seconds after its footer shows**: the stock bridge notes that agy's account check is not settled for about 7 to
9 s after the launch and that a message typed into that window is swallowed; the real run only shows that a pick sent
again a moment after the wake was accepted. If agy does not take the command, the call ends with "did not show the
requested model choice" (nothing submitted, the text removed). Also not seen: agy cutting or wrapping a long row (a row
that does not fit on one row of the pane is not recognised, so a pane narrower than about 50 columns cannot switch the
models of the default catalog: it fails with "did not show"), a selection that is shown by colour only, how agy reacts to
`C-a`, `C-k` and `Escape` (the first two are what Omnigent's own delivery sends it), and a hint that really wraps in a
narrow pane (no capture of one exists; the tests wrap it themselves, at spaces and in the middle of words).

**What the person gets back.** Every failure is a `RuntimeError` that carries the reason, the HTTP status and the error
code, and the runner's handler returns them, so a server's notice can show a specific detail instead of "Request failed
on the runner":

| situation | status | `error` | what the detail says | `waiting_on_person` |
|---|---|---|---|---|
| agy is working | 409 | `session_busy` | Wait until Antigravity is idle before changing its model. | no |
| text in the input box | 409 | `antigravity_native_input_not_empty` | Clear the text in the Antigravity terminal's input box before changing its model. | yes |
| the tmux target is not advertised | 503 | `antigravity_native_terminal_unavailable` | antigravity-native tmux target was not advertised within 5s (is the agy terminal running on this host?) | no |
| the terminal exited | 503 | `antigravity_native_terminal_exited` | The Antigravity terminal exited; restart the session. | no |
| agy is still starting (no idle footer, no working marker, within the time the deadline leaves) | 503 | `antigravity_native_not_ready` | Antigravity is still starting: its prompt was not ready after <N> s, so nothing was typed into the terminal. Try again in a moment. | no |
| the list did not show the model | 503 | `antigravity_native_picker_not_shown` | Antigravity did not show the requested model choice within <N> s; no command was submitted. | no |
| the row is not the highlighted one | 503 | `antigravity_native_model_not_selected` | Antigravity's list did not highlight <name> within <N> s, so Enter was not pressed and no command was submitted. | no |
| Enter was lost | 503 | `antigravity_native_model_unconfirmed` | Antigravity did not take the command; it was removed from the input box. Try again. | no |
| no answer | 503 | `antigravity_native_model_unconfirmed` | Antigravity did not confirm the switch to <name> within <N> s. The command was submitted, so it may still apply; check the model shown in the terminal before trying again. | no |
| agy applied another model | 503 | `antigravity_native_wrong_model` | Antigravity applied <active> instead of <name>; the terminal is now using <active>, not the model it had before. | no |
| the time ran out before anything was typed | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time, so nothing was typed into it. Try again. / Only <N> s were left for the model change, too little to do it safely, so nothing was typed into the terminal. Try again. / The server did not answer in time (or refused) when asked for the labels of the session, so nothing was typed into the terminal. Try again. (The same words for an error, a refusal, a body that is not the labels or no answer at all; it comes at once for the first three, after at most 2 s for no answer, and does not spend the wait for the terminal.) | no |
| the time ran out after the typing, before Enter | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time; Enter was not pressed and no command was submitted. / Not enough time was left to wait for Antigravity's answer, so Enter was not pressed and no command was submitted. | no |
| the time ran out at Enter | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time after Enter. The command may have been submitted, so it may still apply; check the model shown in the terminal before trying again. | no |
| the runner's last resort: the call did not return | 503 | `antigravity_native_model_timeout` | Antigravity's terminal did not finish the model change in time. The command may still be applied; check the model shown in the terminal before trying again. | no |
| another change of this conversation is still running in its terminal | 409 | `antigravity_native_model_change_in_progress` | Another model change of this conversation is still running in its terminal; wait until it is over. | no |
| a message is being delivered to the terminal, or waits for agy to turn idle (the runner's queue holds one, or one has a place in its ingest line that is not served yet; looked at when the request comes and again right before the thread starts) | 409 | `antigravity_native_message_pending` | A message for this conversation is being delivered to Antigravity or is waiting for it to turn idle. Change the model once it has been delivered; nothing was typed into the terminal. | no |
| `agy models` is too slow | 503 | `antigravity_native_model_list_timeout` | 'agy models' did not answer within <N> s; it is still running, so try again in a moment. (When the run itself was given up on after 12 s: "'agy models' did not answer within 12 s.") | no |
| `agy models` fails | 503 | `antigravity_native_model_list_failed` | 'agy models' failed with code <N>; check the Antigravity CLI login. / Could not run 'agy models'; check the Antigravity CLI login. / 'agy models' returned no usable model choices. / Could not start 'agy models' (no thread was available). / Could not read the answer of 'agy models'; check the Antigravity CLI login. | no |
| no model chosen, or one that is not in the catalog | 400 | `invalid_input` | Choose an Antigravity model explicitly. / Model is not in Antigravity's catalog. | no |
| a turn is running, or the pane's status says running or waiting (the handler's own check, made again right before the thread starts) | 409 | `session_busy` | Wait until Antigravity is idle. | no |
| tmux fails, any other error | 503 | `antigravity_native_model_failed` | the generic "Request failed on the runner; see the runner log for details: ..." (the raw text stays in the log) | no |

The handler takes the status, code and detail from the error only when the error carries a dict with a status of 409 or
503 and a string code; for every other error (including a `ValueError`, an `OSError` and a plain `RuntimeError`) the
answer is the generic one, so raw tmux text and paths never reach the client. Before 2026-12-18 all of these except the
handler's own early busy check were that generic 503. When a typed command could not be taken out of the box, the
detail ends with "The text that was typed could not be removed from the input box; clear it in the terminal." The
errors of the model list carry the same attribute (reason, status, code), so a failed `agy models` is shown as what it
is and not as the generic 503; the page's own model menu, which reads the list through the route and not through the
handler, still gets the route's generic answer.

**What the page shows, case by case.** Read in the 0.23.0 server package (`server/routes/sessions/routes_core.py`, the
`PATCH` of a session; `server/routes/_sessions/helpers.py`, `_surface_model_change_forward_failure`). The real run of
2026-12-18 (see "What was checked") saw the 409 and 400 rows on a local copy of the production server code, with the page's
calls replayed over HTTP: the `PATCH` answered 503 with the generic sentence and the live error carried the status and the
detail, as the table says; **no real browser and no production server** were involved, and the page that the production
server serves was not read here and may differ. The page is not part of this kit. The case that matters is a conversation that is bound to a host (`host_id` set) and has a native terminal,
which an Antigravity conversation of this kit's host is. The server forwards the pick to the runner as a `model_change`
event and waits up to 20 s (`_TUI_INJECT_FORWARD_TIMEOUT_S`) for the answer.

| the runner answers | what the 0.23.0 server does | what the person sees |
|---|---|---|
| 204 (the model is switched) | keeps the new selection; no notice. The runner tells the server the model (`external_model_change`, which the server keeps as the model the terminal reported) after it has answered, and publishes a `session.model` event to the page itself when that report fails; the `PATCH` waits for neither | the new model, without a notice |
| 400, 409 or 503 with a `detail` (every row of the table above) | shows the page a live error "The terminal was not switched to <model>: the runner returned status <N> (<detail>). It is still running on its previous model." (code `model_change_not_applied`) and writes the whole answer, code included, to its own log; for a conversation bound to a host it also puts the previous selection back, and the `PATCH` answers 503 "The terminal did not apply the model change. Please check the current selection and try again." (for one with no host it does so only when the session has its own inference setup; otherwise the notice stays and the new selection with it) | the status and the detail, inside that sentence, and, for a conversation bound to a host, the previous model selected again. **Our error code is not part of that text**, so every detail is written to be understood alone. The server's last sentence is its own and is **not true** when agy applied another model or the command may still apply (`antigravity_native_wrong_model`, no answer, the time ran out at Enter, the call did not return): the detail says so in the sentence before it |
| the same, with `waiting_on_person` (text in the input box) | the same sentence, kept in the conversation as an `info` item and not shown as an error; the selection is put back as above | a notice, not an error |
| no answer at all (the runner, or its connection to the server, is gone) | no notice (it logs that no runner was reached); for a conversation bound to a host the previous selection is put back and the same generic 503 answers | only the generic sentence. The runner is built to answer within 15 s (shown with fakes only), so this means a lost runner or connection and not a slow one |
| a body that is not JSON or has no `detail` | the same notice with the status only: "the runner returned status <N>" | the status and nothing about the cause |

The server uses a refusal's `detail` and `waiting_on_person` and nothing else of it (not the status, which it only
prints; not the code). A body whose `error` is `claude_native_model_unsupported` would make the `PATCH` itself answer
400 with that detail and no notice; that code is named for another harness, and it is not used here.

The package's own Claude handler keeps to 18 s of the 20 (`_CLAUDE_CONTROL_BUDGET_S`). A scratch run of the package's own
`WSTunnelTransport` (which carries the server's requests to a host) did **not** apply a request's `timeout`: on that
transport neither the 20 s of the forward nor the 5 s of the runner's report of the model are enforced, so the runner
keeps its own deadlines and does not rely on them.

**Time.** The runner answers the page's model pick within **one deadline of 14 s from the request**, and by 15 s at the
very worst (the server asks 20 s). Every step shares that one deadline and gets the smaller of its own limit and the
time that is left:

| step | limit |
|---|---|
| the catalog | at once when a catalog younger than 300 s is known (the page's model menu has, as a rule, just read it); otherwise `agy models` runs with the deadline less the 6 s the switch needs (8 s at the start), and one run is itself given up on after 12 s. A run that is not over then goes on in its thread and fills the cache for the next try |
| the session's labels (the server is asked which bridge the conversation uses) | at most 2 s, then "nothing was typed". An error, a refusal or a body that is not the labels is the same answer at once; a session that has no labels (an empty mapping, no `labels` key or `null`) is not an error: the conversation's own id then names the terminal |
| finding the terminal | `timeout_s` (5 s) or the time that is left |
| agy's prompt (a terminal that has just started) | the idle footer is waited for, looking every 0.2 s, up to `ready_timeout_s` (10 s) and never past the time that leaves 5.5 s for the rest (the list, the answer, the taking out): with the runner's 14 s up to 8.5 s from the request, less what the model list and the labels took; then 503 "still starting". A terminal that is ready costs nothing |
| typing | only when at least 5.5 s are left (1 s for the list, 2 s for agy's answer, 2.5 s for taking the text out), otherwise "Only <N> s were left ... nothing was typed" |
| the list | 5 s from the typing, or the time that is left less 2 s for the answer and 2.5 s for taking the text out |
| Enter | only when at least 4.5 s are left (2 s for the answer, 2.5 s for taking the text out), otherwise the text is taken out and "Enter was not pressed" |
| agy's answer | 5 s from Enter, or the time that is left less 2.5 s |
| taking out what was typed | about 2.5 s, never past the deadline (a call that is cut says that the text could not be removed) |
| every tmux call | the 10 s of the stock bridge, or the time that is left (the function runs its own `tmux` calls with that limit; the stock helpers each allow 10 s) |

When the time is spent the function stops and says how far the command got: nothing typed, typed and taken out, or
Enter sent and the command perhaps applied (the rows "the time ran out ..." above). The handler is the last resort for a
call that does not return at all (a thread stuck in a system call): it answers at the deadline plus 1 s with 503
`antigravity_native_model_timeout` ("may still be applied; check the model shown in the terminal"), and it keeps the
conversation's marker until that thread is over, so a second request is refused with 409
`antigravity_native_model_change_in_progress` and never types into the terminal a second time (a request that is
cancelled while its thread runs keeps the marker the same way). The server is told the model after the person has been
answered, in the background; a failure of that report publishes the model to the page directly, as before. **When the
person was answered without the switch** (the last resort at 15 s, or the request was cancelled) **and the thread then
ends with agy's confirmation** ("Model set to <name>"), the server is told the model all the same, once, when the
thread ends, so the page does not keep showing the model that the server put back. A thread that ends without the
confirmation (not confirmed, another model applied, an error) tells the server nothing: after "may still apply" the page
can show the previous model until the next turn (whose reader records the model that agy then runs) although agy may
already run the new one; that is as disclosed in the answer's own words. The worst case
is the deadline plus the grace, 15 s; each part is shown with fakes in section H of
`tests/omnigent-agy-model-switch-patch.sh` (a slow `agy models`, a slow terminal, a slow answer, a call that does not
return, every combination of a sweep of deadlines and terminal speeds), and the whole chain with the shipped constants
runs in real time there (a call that does not return is answered at 15 s, a slow list and a terminal that does not
answer end at 14 s, a terminal that never gets its idle footer is answered "still starting" at 8.5 s, and one that gets it
after 2.5 s is switched). The text of 2026-12-17 shared one 5 s deadline across all three waits, and listed the models with up
to 12 s before it started, so a cold list plus a slow switch could run past the server's 20 s.

**The catalog.** `models.py` keeps one catalog for 300 s per process, keyed by the agy binary, and hands out copies.
`agy models` runs in a thread of its own, **one run at a time**: a caller that asks while a run is under way waits for it
and gets its result (or its error), and a run that is more than 17 s old is taken for lost and not waited for again. A
caller with a budget (the handler) that runs out of it gets 503 `antigravity_native_model_list_timeout` and the run goes
on and fills the cache. A failure is never cached and is shared by the callers that waited for that run.
`cached_antigravity_cli_model_options()` only looks, never runs agy and never waits. What is shared: the runner of a
conversation answers the page's request for the models (the `antigravity-model-options` route and the generic one) and
the model change from the same catalog, so a switch that follows a menu that has just been read does not run `agy models`
again. The host's own answer (the frame that `connect.py` handles) is another process and has a catalog of its own.

**Upgrading a host that has the earlier text.** A `bridge.py` that already holds a different `inject_model_command`
is refused ("already has a different inject_model_command"), as before, and so is a `models.py` that is not this
patch's ("models.py exists and is not this patch's file") and any of the other four files that is neither the release's
own nor this patch's result. No release of the kit has carried an earlier text (0.2.19, which is not released yet, is
the first with this patch). A host that a pre-release build or the test bed patched with one is brought up to date in
one of two ways, depending on how its files got into that state. Do it before the host starts (see "A running host").

- **Patched by a pre-release build of this patch** (a step that wrote the files and kept the `.orig` files itself): every
  `.orig` next to the files is the release's own file. Restore `bridge.py` and `native_controls.py` from their `.orig` files,
  delete `models.py`, and run the step again. Tried on a scratch tree patched with the text of the candidate before this
  change: the step then writes those three files, and the other three stay as they were.
- **Patched by hand, or by a mix of texts** (the state of the 0.23.0 test bed of 2026-12-17: no
  `native_controls.py.orig`, a `bridge.py.orig` that already holds an `inject_model_command` of its own, a `models.py`
  that is not this patch's, the other three files already the result): the `.orig` files cannot be trusted, and the
  restore above does not work on it (there is nothing to restore `native_controls.py` from, and `bridge.py.orig` still
  has the function, so the step refuses again). Reinstall Omnigent 0.23.0 so that every file is the release's own
  again (`pi-omnigent repair --update` builds the environment of a host that the plugin installed anew, and stops that
  host first: `docs/OPERATIONS-GOTCHAS.md` section 27), and let the step run. Or do it by hand: delete `models.py` and
  the `.orig` files of the five files below (the patch keeps an `.orig` that exists, so a stale one would stay and be
  restored by the next recovery), put those five files, `harnesses/antigravity_native/bridge.py`,
  `runner/native_controls.py`, `runner/model_option_routes.py`, `host/connect.py` and `runner/app.py`, back from a stock
  0.23.0 wheel, and run the step again. Tried on a scratch copy of the six files of the test bed: the step then patched
  all six to the pinned bytes, with the release's own file as `.orig` of each of the five
  (`tests/omnigent-agy-model-switch-patch.sh`, section D, builds that state and follows these words).

**Guards.** Only 0.23.0 is patched (the version comes from the one `omnigent-<version>.dist-info`); the four files
other than `bridge.py` only when their SHA-256 is that of the release's own file, and the result must have the recorded
SHA-256; `bridge.py` gets the function at one exact anchor (exactly once), every name the function uses must exist in
the file, and the result must parse. A file that is neither the release's own nor this patch's result stops the whole
patch ("not patched: ... -- leaving every file alone"). The files are written models.py, bridge.py,
native_controls.py, model_option_routes.py, connect.py, app.py.

| file (0.23.0) | release's own SHA-256 | patched SHA-256 |
|---|---|---|
| `runner/native_controls.py` | `3c103ab5861bf4ea27589920f163431e774415ad8ad835b00674d3f2c85a7428` | `c431f5eb5a0bb8d98455d4092d99d0c2900edee85babfff1ccef0cb7ee5cec96` |
| `runner/model_option_routes.py` | `20e81f8b15ac1f8113320f26d0caa167cb81d94d35444eb3f31875c652712180` | `64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972` |
| `host/connect.py` | `ddb95f53389f934a0da8864e726336fe4dbf305c32c16cc6f15e548b7b64e6e5` | `cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c` |
| `runner/app.py` | `17ee2990872e90ddcab355899018aacc20a0a23b7cf85d6382638ac9d9148871` | `93ff11daf58d3e48aca97a3df5b3e8a32b4be79d81ae3d5a849f96027c61f6ce` |
| `harnesses/antigravity_native/models.py` | (new file) | `50b86826bcee1db7ee4e3636f5a10f03287d840d94bbe600adb73ceb02aa1082` |
| `harnesses/antigravity_native/bridge.py` | `44995e47f0e39b4a83249cf9ab3c99c553d1eaea9add67e381c4aa162c41bd54` | `45cf3acf15b6ad7319da7069c807b43146392b28bd23ecbffe67d050553636cd` (this patch alone), `2f8a851b3bee14aa69cc5e48fc9033c2be0568024dcc5f4df3f06fd68baa849a` (with the onboarding patch, in either order) |

`runner/app.py` is also accepted in a second state, the one the instructions patch leaves (`c0cce42f...`, which becomes `eef84a68...`
with this patch's change as well), and `eef84a68...` counts as already patched ("Patches that change the same file" below).

**Together with the onboarding patch.** Both change `bridge.py`. The onboarding patch adds a helper and changes one
condition in `_seed_isolated_agy_onboarding_marker`; this patch inserts a function before `send_interaction_keys_via_tui`.
Neither touches the other's text, the two give identical bytes in either order, and `bridge.py.orig` is the release's own
file either way. `tests/omnigent-agy-model-switch-patch.sh`
pins that (section C) on the complete 0.23.0 `bridge.py`.

**What was checked.** The code was written for Omnigent 0.23.0 on 2026-12-05 and corrected on 2026-12-17: a draft in
agy's input box used to be reported as "busy", and choosing the model that was already selected was reported as a failure
although agy had answered "Model already set to ...". Those two versions were tried by hand with agy 1.5.25 on a 0.23.0
test server through the server's own call for a model change (`PATCH /v1/sessions/<id>` with `model_override`): switching
to another model, the same model again, a draft in the input box (refused, draft untouched, then switching after it was
cleared), a model that is not in the list, and the next message, which was delivered and recorded on the new model.

`inject_model_command` and the runner's handler were then **rewritten on 2026-12-18**, by AI, without human review, for
the findings of the review of 0.2.19: the input box before the command (a hint wrapped over rows, the other three modes),
the highlighted row, the model named in agy's answer, separate waits, taking out what was typed, and the specific reasons
above. Until the real run below that text had been run only against fakes: `tests/omnigent-agy-model-switch-patch.sh`
drives the function against a fake agy terminal on a fake clock (a screen built from the captured layout and the strings
of the binary, with made-up model names): the four hints at widths from 80 down to 30 columns, wrapped at spaces and in
the middle of words; text that looks like a hint; the highlighted row, the only row, another row highlighted, ids that are
the start or the end of other ids; answers that name the requested model, another one, a longer or a shorter name, a
wrapped name, a stale answer, an answer that scrolled; the two waits, with a list at 4.4 s and an answer 4.6 s after
Enter; the clearing on each failure, a list that stays open, a terminal that ignores the keys; and the handler (cut out
of the patched `native_controls.py`, and in section I run in the namespace of the real module with the real response
classes). The text of 2026-12-17 is run over the same scenarios as a control and is caught by them.

**A real run, 2026-12-18.** An AI agent ran that text, with the page's model pick, on this machine in a scratch tree
(nothing under the live Pi Agent install or `~/.omnigent` was written): real agy 1.5.25 (the pinned binary) in real tmux;
a host started the way the plugin starts it, on an Omnigent 0.23.0 environment built from the kit's hash-locked
requirements with the kit's five patches applied the way `pi-web-start.sh` applies them (kit commit bb99148, whose file
`omnigent-agy-model-switch-patch.py` is the same file as the one reviewed before this change); and, as the server, a
**local copy of the production server code** (the stock 0.23.0 package with the add-on's `common.py` and
`orchestration.py` laid over it), on the loopback interface. The page's calls were **replayed over HTTP** from the
add-on's web bundle (create a session, read its snapshot, `PATCH` a `model_override`, send a message, read the SSE
stream): **no real browser, no Mac and no production server were used**, so what "the page shows" below is the HTTP answer
and the stream items that the page renders, not a screen that anybody looked at. Of its 13 cases 12 passed:

- a conversation started the way the page starts it and a short turn answered (case 1); the model menu cold (the add-on's
  cold path after a server restart: `[]` at first, the four rows 1.75 s later) and warm (the four rows of agy's
  catalog, in agy's order, in 0.02 to 0.16 s);
- a pick on an idle agy, High to Low: the list was recognised and the switch confirmed, HTTP 200 in 2.389 s of the 20 s
  that the server allows, and the next turn answered with the server's model following; the next pick, Medium, took
  0.613 s; the model that is already set (agy answers "Model already set to ...") 0.663 s; the way back to High 0.613 s.
  Counted over the whole run, **seven picks went through agy's list and were taken** (cases 3, 4, 7a, 8 twice, the retry
  of the wake case below and 10; in 7a the model was already set);
- a pick while agy works: the runner refused with 409 `session_busy` (the `PATCH` returned after 0.077 s), nothing typed,
  the pane unchanged, the selection put back, the essay turn finished; a pick with unsent text in the box: 409
  `antigravity_native_input_not_empty` (0.156 s), the text there once, neither lost nor sent. On both the `PATCH`
  answered HTTP 503 `runner_unavailable` with the generic sentence "The terminal did not apply the model change. Please
  check the current selection and try again.", and the live error (`model_change_not_applied`) carried "The terminal was not switched to <model>: the runner returned status
  409 (<detail>). It is still running on its previous model." (by the page's code the picker swallows the `PATCH`'s
  error, so that sentence is what the person sees);
- a model that is not in the catalog: 400 `invalid_input`, nothing typed (HTTP 503 and the same live error);
- two picks sent 1 ms apart: both HTTP 200 (2.7 s and 3.3 s), the server serialised them, the pane shows both switches in
  order and the server's selection agrees with the footer.

The 13th, **a pick on a conversation that was asleep** (the host had been restarted or the conversation stopped, so the
server woke it and forwarded the pick as soon as the runner was up), **failed three times out of three**: HTTP 503 after
7.9, 4.3 and 3.4 s. The runner refused with "Wait until Antigravity is idle before changing its model." 0.1 to 0.25 s
after its terminal started, before agy had drawn its footer (in the third run: the pane existed with neither marker at
11:26:16.012, the refusal came at 16.143, the idle footer at 16.717 and "Native input ready" at 16.925); the same pick
sent again a moment later: HTTP 200 in 0.729 s. That is what the wait for the prompt (step 2 above) is for.

What that run does **not** show: the layout of agy's list for `/model <id>` was not kept verbatim, so the stricter reading
of this change (every row under the box) has not met a real list; how agy takes `/model` in the first seconds after its
footer shows (see "What was assumed, not seen"); a real browser; a Mac; another agy version.

**This change** (2026-12-18, after the real run; AI-written, not human-reviewed) adds the wait for the prompt, the
refusal while a message is being delivered, the failed labels lookup as an answer of its own, the mirroring of a switch
that was confirmed after the request had been answered, and the reading of every row under the box. It has been run
**only against fakes** and the real package's code, not against a real agy, a real tmux server, a test bed, a server or a
Mac, and the wake case that failed was not repeated on a real agy. The section H of
`tests/omnigent-agy-model-switch-patch.sh` drives it: the function on a fake clock (169 scenarios, among them a terminal
that is slow to advertise, a terminal that is still starting (a blank pane, only the header, the header and one rule, the
box without its footer, the footer after 0.7, 1.2, 2.5, 8 and 9 s), a list and an answer that come late, a tmux call that
hangs at the first call, at the typing, at Enter and at every look, lists with blank rows, headings and doubled rows, and a
sweep of 3240 combinations of deadline, terminal, footer delay and tmux speed, none of which may end after the deadline,
give a reason that is not true of what was typed, or leave the command in the box without saying so; the text of
2026-12-17 is caught by 101 of the 169 and by the sweep); the handler (183 answers in 64 scenarios and four whole-chain
runs: the handler together with the real function on fake terminals, with the shipped constants, and with a terminal
that starts after 2.5 s or never; in section I the same on the real 0.23.0 package); `models.py` against a fake
`agy models` (the 300 s catalog, single flight with five callers, a caller that runs out of time while the run goes on, a
failure shared by three callers and not cached, a stale run, no thread). The recovery for a host that was patched by
hand (below) is built and followed in section D of the same script.

By hand, in scratch trees, not part of CI: the new scenarios were run over the function and the handler of the candidate
before this change (commit 4177797) and fail there: 28 scenarios of the function (the footer that comes late is refused as
busy, the list with a blank row after each row gets Enter pressed and the fake agy applies the other model, a heading or
a doubled row is accepted), and 57 failed checks of the handler's run (a failed labels lookup answered with a guess at the
terminal, a message that is waiting not refused, a switch that was confirmed after the request ended never mirrored).
Earlier, when the tests were written: 20 deliberate changes to the function and 9 to the handler, then 18 to the function
(17 caught; the one that survived removes a clamp that keeps a negative number out of a message and cannot be reached by
a terminal), 13 to the handler (13 caught) and 12 to `models.py` (12 caught, after two checks were added for a cache hit
that handed out the cached rows themselves and for an `agy models` limit of 60 s instead of 12 s, which the first run did
not catch; one more for the function, typing allowed to use the 2.5 s kept for taking the text out, was added the same
way). The changes of this round were not mutated one by one.

**A message that is being delivered.** Omnigent types every message into the same terminal, under its own lock in the
harness process, which the runner's handler does not share. The handler therefore refuses with 409
`antigravity_native_message_pending` when the runner's queue for the conversation holds a message or a message has a
place in the ingest line that is not served yet (which is also true while the message is being typed), and looks again
right before the thread that types starts. What is left: a message that reaches the ingest line **after** that last look,
while the 0.3 to 3 s of the switch run, can still be pasted while `/model` is typed or the list is open; its paste and the
switch's clearing (C-a, C-k) can then spoil each other, so that the switch ends with "did not show" or a message is
lost. Closing that would mean holding the ingest line for the length of a switch, which this patch does not do. It is
rare, not measured, and not reproduced. Do not change the model while a message is being sent.

**Not done.** A real browser and a Mac (the page's calls were replayed over HTTP, so the picker's own state and the
notice were read from the add-on's bundle and not seen); the list for `/model <id>` as agy draws it, captured verbatim;
this change on a real agy, in particular the wake case again and a pick in the first seconds after agy's footer shows;
a real agy that is slow to start (the wait is at most 8.5 s from the request with the runner's 14 s, and a slower start
ends with "still starting"); other agy versions; a host that `install.sh` installed (the real run applied the patches
to a scratch environment). The web page: no Omnigent page has a model menu for Antigravity in the packages read, so the
list and the switch are reachable only through a server that adds its own page and routes (the model-options route and
`PATCH /v1/sessions/<id>`), not through the page that ships; how a server shows the details above was read in the 0.23.0
package and seen once in the replay of the real run, not in a browser. Releases other than 0.23.0: the patch skips them;
a release with different files needs new fixtures, new hashes and a new read of the code.

## Finding the right agy port (`omnigent-agy-rpc-port-patch.py`)

**What goes wrong in 0.23.0.** Omnigent finds the connect-RPC port of a conversation's agy by asking the process (its sockets
through psutil, then lsof, then the private launch log it makes agy write). When none of them can name a port for any agy it
decides that the host has a restricted `/proc` and scans every loopback listener for one that answers agy's Heartbeat. Three
things are wrong with that scan: it runs far too early (a cold start asks a fraction of a second after agy was launched, and agy
needs seconds to bind, so on every ordinary start nobody has a port yet, which looks exactly like a restricted `/proc`; the log
then says "restricted /proc", and with two conversations starting close together the scan can answer with the other
conversation's agy); it keeps the wrong listeners (at most 32 are probed and they are the lowest 32, while agy binds random high
ports, so on a busy host its port is never among them); and its cap bounds the number of probes, not the time (32 silent
listeners cost 32 x 2 s).

**What the patch changes**, in `harnesses/antigravity_native/rpc.py` only, and only on the scan path. A port that psutil, lsof or
the launch log can attribute is found exactly as before and stays preferred.

* A cold start falls back to the scan for the pane's own agy only after that agy has run 10 s, no other agy exists (one that is
  its descendant does not count) and no source has a port for it. Before that it keeps polling. Anything that cannot be
  inspected counts as "keep polling": a skipped scan costs a timeout, a wrong one cross-binds two conversations.
* The scan probes the listeners most likely to be a fresh agy first (owned by this user, newest socket first, then the highest
  port; the order uses the uid and inode columns of `/proc/net/tcp`, and falls back to the highest port first on a `/proc` that
  reports neither), keeps the first 32 of that order, and stops after 8 s in total (the first listener is always probed).
* The warning says what was actually established.

**What that means for a user.** A host whose `/proc` really hides agy's sockets, with no usable launch log, waits about 10 s longer
for the first connection than before (the cold start allows 20 s in all). A host that was only ever hitting the early scan no
longer logs the misleading warning and no longer risks binding another conversation's agy. Nothing else changes.

**Guards.** Only 0.23.0 (0.24.0 has the same `rpc.py`, byte for byte, but nothing here was read or run against it; `--expected-version
0.24.0` widens the gate). The file must be the release's own (`7a796a82...`) and the result must be `d709fa95...`; a file that is
neither is left alone. `rpc.py.orig` is kept, a symlink makes the patch refuse, the file is replaced and never written in place.

**What was checked.** The tests run the real patched logic against the real original, with a fake `/proc/net/tcp` of 233
listeners (the original loses agy's port, the patched scan finds it within the cap), a fake clock for the time budget, the
cold-start decision table and the untouched exact attribution. Not done: a host installed by this kit, a real agy, a busy real host.

## Agent instructions for Antigravity (`omnigent-agy-instructions-patch.py`)

**What is missing in 0.23.0.** The `antigravity-native` row of the harness table says "instructions: not delivered": whatever the
author of an agent wrote as its instructions, the framework guidance for the session and the memory index never reach agy, and
every launch logs "agent instructions not delivered ... harness=antigravity-native". Omnigent 0.24.0 delivers them as an
always-on agy "rule" (a markdown file with `trigger: always_on`) in the conversation's isolated Gemini directory. The patch
backports that to 0.23.0, the release the Omnigent server runs, so that hosts and server stay on one release. From 0.24.0 on it is
not needed and not applied.

**What it changes** (five files, written in this order so that every intermediate state imports):
`harnesses/antigravity_native/bridge.py` gets `write_agent_instructions()`; `runner/native/orchestration.py` takes the agent spec,
composes the startup text and writes the rule before agy starts; `runner/resource_routes.py` (the terminal-ensure route) and
`runner/app.py` (create-session) resolve the spec too; and `harness_plugins.py` last, where `antigravity-native` becomes
`AGENT_STARTUP_ADDITIVE`, which silences the warning only once everything above is in place.

**Where the text goes, and who can read it.** One file per conversation, `<bridge dir>/agy-home/.gemini/config/rules/omnigent_instructions.md`,
mode 0600, in the runner's private per-conversation directory (0700, removed with the conversation). It holds what agy is meant to
be told: the agent's instructions, the framework guidance and the memory index, and nothing from the user's files. It is not in the
user's workspace or in their real `~/.gemini`, and it is not on a command line. agy sends it to its model as part of the context,
which is what delivering instructions means. The write refuses to leave the isolated directory (a `config` or `rules` that is a
symlink to somewhere else raises before anything is created), replaces a symlink at the rule file instead of following it, and
writes through a dotted temporary file that is renamed over the old one.

**Where it differs from 0.24.0, on purpose.** It resolves the spec on the ensure route as well as on create-session (that is the
path that matters after the first start: an idle reap, a runner restart and a turn for a reaped pane all re-create the terminal
through it); when the lookup fails it keeps an existing rule instead of replacing it with the framework guidance alone; it catches
any `Exception` from the lookup (0.23.0 has no `AgentSpecFetchError`), never `BaseException`, and logs the type only. The CLI
wrapper `omnigent antigravity` is not covered; hosts do not use it.

**Guards.** Only 0.23.0. `orchestration.py`, `resource_routes.py` and `harness_plugins.py` only when they are the release's own
file; `app.py` when it is the release's own file or the one the model-switch patch leaves (each with its recorded result);
`bridge.py` at one exact anchor, and it must parse and still define what the function uses. Everything is checked before the first
byte is written, a file in a state the patch does not know stops the whole patch, and if a write fails part way the files written
so far import and work (the capability table is last, so it never claims a delivery that is not wired) and the next run finishes.

**What was checked, and what was not.** The functions the patch writes were run directly (what is written, where, with which mode,
symlinks, directories, neighbours, a second launch, a resume, a failed lookup), the guards and the composition with the other
patches. **Not verified: that agy 1.5.25 really loads `<gemini_dir>/config/rules/*.md` under `--gemini_dir`, and what size it
accepts.** No agy was run for this patch. Upstream wrote this channel for agy, so it is expected to work; before telling users it
does, give an agent instructions that contain a random word, start a conversation with it and ask the agent to repeat the word.

## Patches that change the same file

| file | changed by | states it can be in |
|---|---|---|
| `harnesses/antigravity_native/bridge.py` | onboarding, model-switch, instructions | the release's own; any subset of the three. The function the model-switch patch adds and the one the instructions patch adds go in at different anchors, the onboarding patch changes a helper and a condition: any order ends in `24a4886b...` |
| `runner/app.py` | model-switch, instructions | stock `17ee2990...`; model-switch only `93ff11da...`; instructions only `c0cce42f...`; both `eef84a68...` |

Both patches that gate `app.py` by its SHA-256 know all four states: the instructions patch maps `17ee2990 -> c0cce42f` and
`93ff11da -> eef84a68`, the model-switch patch maps `17ee2990 -> 93ff11da` (`GATED`) and `c0cce42f -> eef84a68` (`ALSO_GATED`,
with the diff for the line numbers of that text, which is `tests/fixtures/omnigent-0.23.0/app.py.model-switch.after-instructions.diff`),
and takes `eef84a68` as "already patched". The first draft of the instructions patch knew the model-switch patch's result, but the
model-switch patch did not know the instructions patch's, and because the step runs the model-switch patch at every start, the
file the instructions patch had left was refused every time ("neither the release's own file nor this patch's result") and
`--strict` failed. A patch that changes a file another patch gates by hash has to be known by that patch; adding one to the table
means adding its states to the others and a case to `tests/omnigent-patch-composition.sh`, which applies all five real patches to the
complete 0.23.0 files in eight orders, pins the final bytes of the eleven files they change and the "already patched" answer of
every patch afterwards, and shows with the first draft (`ALSO_GATED` emptied) that it would catch the refusal.

## The fixtures

`tests/fixtures/omnigent-0.23.0/` holds files of the Omnigent 0.23.0 wheel, byte for byte, so that CI needs no network and no
Omnigent install, in two layouts that were written separately and are kept side by side:

* **nested**, the wheel's own layout under `omnigent/`: the five files the model-switch patch checks or changes
  (`harnesses/antigravity_native/bridge.py`, `host/connect.py`, `runner/app.py`, `runner/model_option_routes.py`,
  `runner/native_controls.py`). `SHA256SUMS` lists their hashes and `PROVENANCE.txt` names the wheel (URL, SHA-256, the RECORD
  digests of the five files). Read by the model-switch, onboarding and step tests.
* **flat**, six files of the same wheel in the directory itself (`rpc.py`, `bridge.py`, `harness_plugins.py`, `orchestration.py`,
  `app.py`, `resource_routes.py`; manifest `SHA256SUMS.flat`; see `README.txt` there). Read by the rpc-port and instructions tests.

`bridge.py` and `app.py` are in both (about 570 KB twice); `tests/omnigent-patch-composition.sh` fails if the two copies ever
differ. Folding the flat set into the nested layout would remove that and has not been done: it means editing both patches' tests.
The Pi model-options patch has its own two fixtures, `tests/fixtures/omnigent-0.16.0-pi_native-credentials.py` and
`omnigent-0.23.0-pi_native-credentials.py`. The tests that need the complete tree (the step's and the composition test)
assemble it from these.

Omnigent is Apache-2.0 ("Copyright (2026) Databricks, Inc."); the wheel's `LICENSE`
and `NOTICE` sit next to the files, unchanged. `.gitattributes` marks the directory `-text -diff`, so no line-ending
conversion can change a byte. Do not edit them: the tests compare them with the recorded hashes and with the wheel's
RECORD.

## Tests

| test (all in CI; the layers on the real package need `tests/ci-real-environment.sh`, which CI runs) | what it covers |
|---|---|
| `tests/omnigent-agy-model-switch-patch.sh` | the fixtures and the patch's tables · the apply (six files, `.orig`, modes, hard links, `--check`, idempotence) · both application orders with the onboarding patch · every guard (changed files, foreign `models.py`, another `inject_model_command`, anchor, missing helper, other versions) and the recovery of a host that was patched by hand (the state of the 0.23.0 test bed of 2026-12-17: refused, and patched after the steps of "Upgrading a host that has the earlier text") · write failures and planted names · concurrent runs · the scope guard · `inject_model_command` against a fake agy terminal on a fake clock (the box before the command with hints wrapped over rows and text, a terminal that is still starting (the wait for the idle footer), the highlighted row and the reading of every row under the box, the model named in agy's answer, the waits, the deadline (a slow terminal, a slow list, a slow answer, a hung tmux, a sweep of 3240 combinations), clearing on every failure; the text of 2026-12-17, kept in `tests/fixtures/agy-inject-model-command.2026-12-17.py`, is the control) · the runner's handler (the one deadline, the shared catalog, the labels lookup that fails or is empty, the refusal while a message is being delivered, the answer before the server is told and the mirroring of a switch that was confirmed late, one change at a time, reason, status, code, `waiting_on_person`, the generic answer for everything else, and with the real function on fake terminals on the real clock) · `models.py` against a fake `agy models` (the 300 s catalog, single flight, a caller that runs out of time, failures). With `PA_TEST_OMNIGENT_PYTHON` (a python that has Omnigent 0.23.0): the patched real package imports, and the same scenarios run on the real bridge module and in the namespace of the real `native_controls` (CI sets that variable from `tests/ci-real-environment.sh`; where `PA_TEST_REQUIRE_REAL` or `CI` asks for it, the layer fails instead of being skipped when it cannot run) |
| `tests/omnigent-apply-patches.sh` | the table and the contract of every row · the step with fake patches (order, arguments, failures, hangs, timeouts, `--strict`) · a running host (deferral, `--running-host ignore`, the step is not mistaken for a host, the `ps` branch) · the real patches through the step on a 0.23.0 tree, and on a 0.16.0 tree (the first start after an upgrade from 0.2.18: the two patches that know 0.16.0 apply, the other three say SKIPPING, nothing else is written, exit 0, with or without a host running) · the wiring (start script, hook, `install.sh`) |
| `tests/omnigent-agy-onboarding-patch.sh` | the onboarding patch, now also on 0.23.0 (its function text is the same as 0.16.0's); with an installed Omnigent 0.23.0, the patch applied to the real `bridge.py` |
| `tests/omnigent-agy-rpc-port-patch.sh`, `tests/omnigent_agy_rpc_port_behaviour_test.py` | the rpc-port patch: apply, idempotence, every guard, concurrent runs, and the patched logic against the original on a fake `/proc/net/tcp` and a fake clock; with a python that has psutil and httpx, and with an installed Omnigent, the same on the real library and the real package |
| `tests/omnigent-agy-instructions-patch.sh`, `tests/omnigent_agy_instructions_behaviour_test.py` | the instructions patch: apply, idempotence, every guard (a write that fails after each possible number of files, no space, symlinks), the functions it writes run directly, composition with the onboarding and model-switch patches; with a python that has Omnigent 0.23.0 and an installed one, the five patched files import and run next to the real package |
| `tests/omnigent-patch-composition.sh` | the five patches together on the complete 0.23.0 files: the fixtures and the patches' beliefs about `app.py` agree, all five through the step (pinned bytes, `.orig`, "already patched" with `--strict`), eight orders, the control that fails without the model-switch patch's second `app.py` state, and the CI workflow and this page name every patch of the table |
| `tests/test_omnigent_model_options_patch.py` | the Pi picker patch on 0.16.0 and 0.23.0: the fixtures are the wheels' own files, apply, idempotence, `--check` ("needs the patch" for a pristine file, "would be converged to the current edition" for one that an earlier edition left; both write nothing), the guards, the 0.23.0 picker as patched, and the wiring (the step lists the script first, with `has_check` true and not host-loaded); optional layers with the real 0.23.0 package and the real Pi |
| `tests/model-options-hook.sh`, `tests/native-maintenance-consumers.test.py` | the plugin hook runs the one step, and a step that fails or is missing does not stop the install |
