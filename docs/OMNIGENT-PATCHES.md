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
  plugin has not installed Omnigent yet, or when the step is not installed. On Linux `pi-web.service` runs that block on
  its own first, as its `ExecStartPre=` (`pi-web-start.sh --omnigent-patches`), and the rest of the start after it
  (`--no-omnigent-patches`), so that the block has ended before the connection service, which starts the host, can
  start ("A running host"). Without an argument the script runs the block itself, as on a Mac.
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
* one thing can keep it out at that start too, and the step says "NOT applied now" again, with the pids. The MCP
  bridge of a native terminal (Claude Code, for one) runs from this Omnigent in a `tmux-spawn-*.scope` of its own and
  outlives the restart while its conversation is open: the same process that can keep the plugin's replacement of
  Omnigent pending (`docs/OPERATIONS-GOTCHAS.md` section 28, "The one restart"). This is in the plugin's notes and one
  live host's process layout. Kit 0.2.19 had a second one on Linux: the connection service
  (`woow-native-connection.service`, ordered after `pi-web.service`, which systemd counts as started as soon as its
  `ExecStart=` is forked) could start the host before `pi-web-start.sh` came to this step, or while it wrote; the step
  reads the process list once, at the first patch that the host loads. From 0.2.20 on `pi-web.service` runs the step as
  its `ExecStartPre=`, and systemd does not count the unit as started, so does not start the connection service, before
  that has ended (checked with a real systemd user manager and two test units, not on a host). `pi-agent doctor` says
  which patches are not in place (it asks this step with `--check`) and whether the host started before they were last
  written. The patch is then applied at a later start at which nothing runs from this Omnigent: close those
  conversations, and restart again.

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
and 0.26.0 packages has no model menu for Antigravity at all. A server that offers one carries its own page and
server routes.

**What it adds, on the host side only.**

| file of the Omnigent package | change |
|---|---|
| `harnesses/antigravity_native/models.py` (new) | runs `agy models` (one `<id><TAB><display name>` per line), strips escape codes, skips rows without a tab, with an invalid id or with control characters, keeps the first of duplicates. A process keeps **one catalog for 300 s** (a failure is never cached), starts **one run of `agy models`** for any number of callers that ask while it runs, and lets a caller that is short of time stop waiting, with an error that says so, while the run goes on and fills the cache ("The catalog", below) |
| `harnesses/antigravity_native/bridge.py` | `inject_model_command`, inserted before `send_interaction_keys_via_tui` (one function; its helpers are nested in it) |
| `runner/native_controls.py`, `runner/app.py` | a `model_change` for an `antigravity-native` conversation selects the model in agy, within one deadline of 13 s ("Time", below); the answer does not wait for the server to be told the model; two changes of one conversation never run at once, and none starts while a message of Omnigent is being delivered to the terminal or waits for agy to turn idle, or while the runner is driving a turn of the conversation (409; the thread that types asks the runner again, "A message that is being delivered", below); that look at the runner's own tables does **not** read the table of the terminal's reported status, which a woken conversation's replayed history fills ("The runner's look", below); labels of the session that the server did not give are an answer of their own ("the server did not answer", at once, nothing typed), not a guess at the terminal; the handler returns the reason, status and code of a refusal (below); a `model_change` that reaches the runner while it cannot name the conversation's harness (the first message of a conversation was just taken in) waits for it, and is never answered 2xx without the terminal having been asked ("A pick right after the first message", below) |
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
   footer**: the idle footer, with the composer drawn above it and empty (or holding only agy's own hint); a box without
   its footer is not enough, and neither is a header. It looks every 0.2 s, up to `ready_timeout_s` (10 s) and never
   longer than the time that the list, agy's answer and the taking out still need (5.5 s before the deadline: with the
   runner's 13 s, up to 7.5 s from the request, less what the model list and the labels have used). When it does not come: "Antigravity is still starting: its prompt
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
   the box is looked at before the footer, otherwise a draft is reported as "busy". **The box is found where agy draws
   it**: its input row (it starts with `>`, or is a paste placeholder) between the two lowest rule rows of the pane,
   directly above the list or the footer. It is judged only once that row, or the idle footer, is on the screen: the
   header of a terminal that is starting is not taken for text in it, and neither are the borders of a table or a code
   block that agy replays above a box that is not drawn yet (rule-like rows too: the text before this change took any
   two of them for the box, and refused the pick as text in it). Known limit: a replayed block whose own lowest two
   rules enclose a row that starts with `>` (a quotation between two horizontal rules, say) is taken for the box; the
   pick is then refused as text in it (fail closed, nothing typed).
4. **The list.** It types the command and waits up to `timeout_s` (5 s, counted from the typing) until the box holds
   exactly the command, agy's list shows a row of the requested model (**the id is the key**: the last field of the row is
   the requested id, whole, with something in front of it; the name in front of it is not compared, see "The name is not part
   of the key" below), agy's key hint "enter Select" is under the box, **and that row is the highlighted one** (the only
   row of the list marked with `>`) **or the only row of the whole list**. The list is read as **every row under the
   input box**, from the box's lower rule down to the key hint (or the footer): each row that is not blank counts, so
   a heading or a second row next to the requested one means that it is not "the only row", and a **blank row between
   two rows** is a layout that nobody has seen, so nothing is concluded from the rows (neither "only row" nor
   "highlighted") and Enter is not pressed. (The text of the morning of 2026-12-18 looked only at the rows next to the
   requested one, up to a blank row. A review probe with the four rows of the catalog, a blank row after each, the
   highlight on High and a request for Low made it take Low for "the only row" and press Enter; agy applied High. That
   was shown with the fake terminal, not with a real agy.) A list that is not under the box (the fake terminal can
   draw one above it) is not agy's list, and nothing is picked from it ("Only what is under the box" below; kit 0.2.19
   accepted one through its `>` marker). A row that is merely visible
   is not enough: with two rows and no marker, or another row marked, Enter is not pressed ("Antigravity's list did
   not highlight <name>, so Enter was not pressed and no command was submitted."). It never moves the highlight with
   the arrow keys. A model whose id is the start of another model's id can therefore not be switched when agy
   highlights the other row first.

   **The name is not part of the key (2026-12-19).** A row of agy's list reads `<name>  <id>`. The text of the round before also
   required the row to carry the catalog's display name (the one `agy models` prints), and a test on a real agy met a list that spelled
   one model's name otherwise than `agy models` did (`Gemini 4 Hydrogen (High)` against `Gemini Hydrogen (High)`): the row was on the
   screen, highlighted and right, it was not recognised, and the pick ended after 5 s with "did not show the requested model choice"
   and nothing submitted. The id is what identifies a model, so a row is the requested one when its **last field is exactly the id**.
   Another id that starts with the requested one (`m-high-fast` for `m-high`) or ends with it (`x-m-high`) has another last field, and
   so has a row with something after the id; a line that holds nothing but the id is the end of a row that a narrow pane wrapped, not a
   row; the box's own row (`> /model <id>`) is not a row of the list. **What agy draws under the input box is its list**: the rows
   between the box's lower rule and the first row of agy's own frame under it (a rule, the key hint or the footer), blank rows
   right under the box skipped; a frame row as the first thing under the box means that nothing is drawn there. That holds whether or
   not the id is in it ("No matches" before the catalog is loaded, other models): a row elsewhere on the screen that ends with the id
   (a transcript row such as `> use <id>`) is not taken for it, and when nothing at all is drawn under the box agy's list is not open
   and no row is looked for elsewhere ("Only what is under the box" below). The name that the highlighted row carries is kept for step 5.
   When the wait ends while a row of exactly this id is under the box, the refusal says what kept Enter from being pressed and not
   that the list "did not show": the box did not read the command (`antigravity_native_input_changed`), the key hint of an open list
   is not under the box (`antigravity_native_list_not_open`), or another row is highlighted (`antigravity_native_model_not_selected`).

   **Only what is under the box (0.2.20).** Kit 0.2.19 read two things from the whole screen. When nothing at all was drawn under
   the input box, it looked for a row of the id elsewhere, for a list drawn above the box (a layout that no real agy has shown), and
   picked it there through its `>` marker; and it took the key hint "enter Select" anywhere on the screen for an open list. A message
   of the person in the transcript that starts with `>` and ends with the id (`> please use <id>`), on a screen that still showed a
   key hint, was then taken for the highlighted row of an open list, and Enter was pressed with no list open: the pick ended 503
   `antigravity_native_model_unconfirmed` instead of `antigravity_native_picker_not_shown` (finding R6-1 of the review of 0.2.19; no
   other model could be picked that way). Without such a message, the key hint alone made it send the pair of keystrokes of an empty
   list (below) for a list that was not there, made the clean-up press Escape, and made the refusal say that the typed text could
   not be removed when the box was empty. Both are now read only under the box: the rows of agy's list are the rows between the
   box's lower rule and the key hint or the footer (blank rows right under the box are skipped), and the list is open only when its
   key hint is in that part of the screen. When
   nothing is drawn there, agy's list is not open: nothing is concluded, Enter is not pressed, no pair of keystrokes and no Escape
   is sent, the box is cleared, and the answer is 503 `antigravity_native_picker_not_shown`. A list drawn above the box is not taken
   for agy's list either. Every capture of a real agy shows its footer under the box while the box holds text and no list is open,
   so the layout that the fault needs (nothing under the box) has only been drawn by the fake terminal (`blank_under_box` in
   `tests/omnigent-agy-model-switch-patch.sh`): the fault was found by an AI review and shown with the fake terminal, not on a real
   agy. The scenarios that show it fail on the function of 0.2.19 (Enter pressed, or "could not be removed" for an empty box) and
   pass on this one. Added after the AI review of this release: agy's key hint in the transcript and not under the box neither holds
   back an answer for another model nor sends an Escape; a box that vanishes after the command was typed answers
   `antigravity_native_picker_not_shown` and sends neither Escape nor Enter; a quotation of the person between two rules in the
   history is not taken for the box; two blank rows between the box and the list still pick the row (253 scenarios).

   **A list that is empty after a wake.** agy 1.5.25 loads its model catalog a while after it has drawn its prompt (in the
   second real run it had loaded it at the latest 1.0 s and 2.5 s after the empty list was drawn, in the two attempts in which a key
   was sent by hand; in one of eight unaided attempts the list refreshed on its own, 5.6 s after the pane appeared). A list that agy draws for `/model <id>`
   before that reads "No matches" (then a blank row, the key hint and the footer) and **stays so, however long it is
   waited for**: agy reads its list again only when a key arrives (a wait of 9 s instead of 5 failed three wakes out of
   three; one extra pair of keystrokes made the same pick succeed). So while the box reads exactly the command, agy's
   list is open (its key hint "enter Select" is under the box) and no row of the id is in it, about every 0.8 s (the first 0.8 s
   after the typing, the last at least 0.3 s before the wait ends) it sends a pair of keystrokes, `BSpace` and then the
   last character of the id (two `send-keys`, the second with `-l`). The text of the box is the same afterwards, and
   agy reads its list again. After each pair it looks until the box reads exactly the command (agy has 0.6 s to draw
   it); a box that reads anything else is taken out, Enter is not pressed and the pick is refused: 503
   `antigravity_native_input_changed` ("The input box of Antigravity did not read the command after agy was made to
   read its list again, so Enter was not pressed and no command was submitted. Try again."), or, when the runner says
   that a message is being delivered, the pending-message answer, with the box left alone if the delivery has taken it
   over. No pair is sent when the box does not read the command (somebody typed into it), when no list is open, or when
   a row of the id is already shown. Enter is pressed under the same rule as before, and only for a row that is shown:
   the pair does not make Enter any more likely. A catalog that needs more than the 5 s of the wait after the typing
   still ends with "did not show" (the next pick works: the catalog is loaded by then).
5. **Enter and the answer.** After Enter it waits up to `confirm_timeout_s` (5 s, counted from Enter, so a list that
   took 4 s does not shorten the answer's wait) for a new "Model set to <name>" or "Model already set to <name>" row.
   What is new is found by comparing the answers on the screen before Enter with those after it (older ones scroll
   off the top), and the last new one decides. It succeeds only when that name **is a name that agy itself gave the requested
   model**: the catalog's display name (`agy models`), or the name that the row carried which was the highlighted (or the only) one
   when Enter was pressed (each exactly, or followed by ":" and agy's own detail; a name that merely starts with one of them, or is
   the start of one, is another model, and the name of a row that was not the selected one is not accepted: nobody pressed Enter on
   it). agy's answer follows the spelling of its own list: in the 27 picks of the fifth real run it did so every time, also in the
   10 in which `agy models` had been made to spell the names otherwise,
   and then **as soon as that row is on the screen, whole, and new since Enter**: agy does not have to be idle, and the
   box is not looked at. (A message that is sent right after the pick keeps agy busy for as long as its turn runs; the
   text before this change took the answer only when agy was idle again or after the 5 s, and in the second real run
   four of the five picks that won the race against a message were answered after 3.04, 3.99, 4.14 and 5.37 s, and the
   fifth after 0.58 s, which is what a pick on an idle agy takes.) A row that was on the screen before Enter, such as the answer of an earlier switch, **never counts**,
   whatever it says. If the last new row names **another model**, it does not report success: it waits until agy is idle
   again or the 5 s are over, and the detail says which model the terminal is now on. A long name that agy wrapped over
   two rows is read from both rows; the message names the first row only.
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
capture; the binary also has `Model set to <name>: <detail>`), the paste placeholder (the stock bridge's own pattern). The spelling of a
name is not fixed by the binary: that capture and a test of the series read `Gemini 4 Hydrogen (Low)` in agy's list, and on 2026-12-19 the
same pinned binary printed `Gemini Hydrogen (Low)` in its list, in `agy models` and in its answer; that is why a row is recognised by its id (step 4).
The captures from the test bed are not kept in the repository because they contain an account address; the
fake terminal of the tests is built from their layout and uses made-up names.

**What was assumed, not seen.** The list for `/model <id>` was assumed to look like the slash menu in the capture of the
test bed. The first real run (below) kept no capture of it; **the second one did** (2026-12-18, "A second real run"): the
list sits directly under the box's lower rule with no heading, `> ` marks the highlighted row and the others are
indented, the model names are padded to one column, the rows are contiguous, then one blank row after the last row, the key
hint and a footer that holds only the model (no "? for shortcuts" and no "esc to cancel" while a list is open). That is
what steps 3 and 4 read, the fake terminal draws it, and a scenario compares the fake's four screens with the capture.
**Still not seen**: a blank row between two rows, or a row under the box that is neither a row, the key hint nor the footer
(a heading, say): agy drew neither, so the branches that refuse them (every pick refused with "did not highlight") have only
met the fake terminal; a list above the box (not taken for agy's list since 0.2.20; kit 0.2.19 accepted it through its `>`
marker), and nothing at all under the box while it holds text and no list is open (R6-1, above); **agy while it starts**: no capture of a
booting pane exists. The fake shows a blank pane, only the header, the header and one rule, a box without its footer, and the
rule-like borders of a table or a code block above a box that is not drawn yet (what agy replays while it starts is itself an
assumption); the real runs recorded only that a pane existed with neither marker on it and that the idle footer was on the
screen 0.55 to 0.7 s later (it is not known whether the box was drawn in that time). **Whether agy takes `/model` typed in the
first seconds after its footer shows**: the stock bridge notes that agy's account check is not settled for about 7 to 9 s after
the launch and that a message typed into that window is swallowed; the second run typed the command 0.33 s after the footer;
agy drew its list for it (empty at first, step 4), and the two picks that were given a key by hand were taken, 5.6 s and 7.3 s
after the `PATCH` (a wake takes about 4 s of that). So the swallowing that the note describes was not seen in those two, and it is
not shown that it never happens. If agy does not take the command, the call ends
with "did not show the requested model choice" (nothing submitted, the text removed). Also not seen: agy cutting or wrapping a
long row (a row that does not fit on one row of the pane is not recognised, so a pane narrower than about 50 columns cannot
switch the models of the default catalog: it fails with "did not show"), a selection that is shown by colour only, how agy
reacts to `Escape` (`C-a` and `C-k`, the keys of Omnigent's own delivery, cleared the box and closed the list in the second
run, sent as two separate `send-keys`), and a hint that really wraps in a narrow pane (no capture of one exists; the tests
wrap it themselves, at spaces and in the middle of words).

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
| the list did not show the model (no row under the box whose last field is the id; also when nothing is drawn under the box) | 503 | `antigravity_native_picker_not_shown` | Antigravity did not show the requested model choice within <N> s; no command was submitted. | no |
| the box did not read the command after agy was made to read its list again (the pair of keystrokes of step 4) | 503 | `antigravity_native_input_changed` | The input box of Antigravity did not read the command after agy was made to read its list again, so Enter was not pressed and no command was submitted. Try again. | no |
| the wait ended with a row of the id under the box and the box not reading the command | 503 | `antigravity_native_input_changed` | Antigravity's list shows a row for <id>, but the input box did not read the command, so Enter was not pressed and no command was submitted. Try again. | no |
| the wait ended with a row of the id under the box and no key hint of an open list ("enter Select") under the box | 503 | `antigravity_native_list_not_open` | Antigravity shows a row for <id>, but not the key hint 'enter Select' of an open list, so Enter was not pressed and no command was submitted. | no |
| the row of the id is not the highlighted one | 503 | `antigravity_native_model_not_selected` | Antigravity's list did not highlight <name> within <N> s, so Enter was not pressed and no command was submitted. | no |
| Enter was lost | 503 | `antigravity_native_model_unconfirmed` | Antigravity did not take the command; it was removed from the input box. Try again. | no |
| no answer | 503 | `antigravity_native_model_unconfirmed` | Antigravity did not confirm the switch to <name> within <N> s. The command was submitted, so it may still apply; check the model shown in the terminal before trying again. | no |
| agy applied another model | 503 | `antigravity_native_wrong_model` | Antigravity applied <active> instead of <name>; the terminal is now using <active>, not the model it had before. | no |
| the time ran out before anything was typed | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time, so nothing was typed into it. Try again. / Only <N> s were left for the model change, too little to do it safely, so nothing was typed into the terminal. Try again. / The server did not answer in time (or refused) when asked for the labels of the session, so nothing was typed into the terminal. Try again. (The same words for an error, a refusal, a body that is not the labels or no answer at all; it comes at once for the first three, after at most 2 s for no answer, and does not spend the wait for the terminal.) | no |
| the time ran out after the typing, before Enter | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time; Enter was not pressed and no command was submitted. / Not enough time was left to wait for Antigravity's answer, so Enter was not pressed and no command was submitted. | no |
| the time ran out at Enter | 503 | `antigravity_native_model_timeout` | The Antigravity terminal did not answer in time after Enter. The command may have been submitted, so it may still apply; check the model shown in the terminal before trying again. | no |
| the runner's last resort: the call did not return | 503 | `antigravity_native_model_timeout` | Antigravity's terminal did not finish the model change in time. The command may still be applied; check the model shown in the terminal before trying again. | no |
| another change of this conversation is still running in its terminal | 409 | `antigravity_native_model_change_in_progress` | Another model change of this conversation is still running in its terminal; wait until it is over. | no |
| a message is being delivered to the terminal, or waits for agy to turn idle (the runner's queue holds one, or one has a place in its ingest line that is not served yet; looked at when the request comes, again right before the thread starts, and by the thread that types: right before it types, at every look at the list, before every pair of keystrokes and right before Enter) | 409 | `antigravity_native_message_pending` | A message for this conversation is being delivered to Antigravity or is waiting for it to turn idle. Change the model once it has been delivered; nothing was typed into the terminal. (Found after the command was typed: "... once it has been delivered: Enter was not pressed and no command was submitted.", with the command taken out of the box first; when the box no longer held the command because the delivery had taken it over, it is left alone and the detail adds "The input box no longer held the command, so it was left alone.") | no |
| `agy models` is too slow | 503 | `antigravity_native_model_list_timeout` | 'agy models' did not answer within <N> s; it is still running, so try again in a moment. (When the run itself was given up on after 12 s: "'agy models' did not answer within 12 s.") | no |
| `agy models` fails | 503 | `antigravity_native_model_list_failed` | 'agy models' failed with code <N>; check the Antigravity CLI login. / Could not run 'agy models'; check the Antigravity CLI login. / 'agy models' returned no usable model choices. / Could not start 'agy models' (no thread was available). / Could not read the answer of 'agy models'; check the Antigravity CLI login. | no |
| no model chosen, or one that is not in the catalog | 400 | `invalid_input` | Choose an Antigravity model explicitly. / Model is not in Antigravity's catalog. | no |
| the runner is driving a turn of this conversation (the handler's own look at the runner's table of turns, made again right before the thread starts and asked again by the thread that types, as above; **the table of the terminal's reported status is not read**: "The runner's look" below) | 409 | `session_busy` | Wait until Antigravity is idle. (From the thread, after the command was typed: "Wait until Antigravity is idle before changing its model: Enter was not pressed and no command was submitted.") | no |
| the runner cannot name the conversation's harness while a message or a turn of it is in flight (its first message was just taken in and its agent is being set up; waited for up to 3 s inside the same deadline, "A pick right after the first message of a conversation" below) | 503 | `session_not_ready` | The conversation's agent is still being set up (its first message was just sent), so the terminal was not asked to change its model and nothing was applied. Try again in a moment. | no |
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
2026-12-18 (see "What was checked") saw the 409 and 400 rows on a local copy of a 0.23.0 server's code, with the page's
calls replayed over HTTP: the `PATCH` answered 503 with the generic sentence and the live error carried the status and the
detail, as the table says; **no real browser and no real server** were involved, and the page of a server that has its own
model menu was not read here and may differ. The page is not part of this kit. The case that matters is a conversation that is bound to a host (`host_id` set) and has a native terminal,
which an Antigravity conversation of this kit's host is. The server forwards the pick to the runner as a `model_change`
event and waits up to 20 s (`_TUI_INJECT_FORWARD_TIMEOUT_S`) for the answer. A conversation that is asleep is woken by the
pick and takes about 4 s to be up before the runner sees the request (the second real run: 3.99 s from the `PATCH` to the
runner; 5 s are allowed for), and the 20 s run from the `PATCH`: 5 s and the runner's 14 s at the worst are 19 s, inside the
wait ("Time", below).

| the runner answers | what the 0.23.0 server does | what the person sees |
|---|---|---|
| 204 (the model is switched) | keeps the new selection; no notice. The runner tells the server the model (`external_model_change`, which the server keeps as the model the terminal reported) after it has answered, and publishes a `session.model` event to the page itself when that report fails; the `PATCH` waits for neither | the new model, without a notice |
| 400, 409 or 503 with a `detail` (every row of the table above) | shows the page a live error "The terminal was not switched to <model>: the runner returned status <N> (<detail>). It is still running on its previous model." (code `model_change_not_applied`) and writes the whole answer, code included, to its own log; for a conversation bound to a host it also puts the previous selection back, and the `PATCH` answers 503 "The terminal did not apply the model change. Please check the current selection and try again." (for one with no host it does so only when the session has its own inference setup; otherwise the notice stays and the new selection with it) | the status and the detail, inside that sentence, and, for a conversation bound to a host, the previous model selected again. **Our error code is not part of that text**, so every detail is written to be understood alone. The server's last sentence is its own and is **not true** when agy applied another model or the command may still apply (`antigravity_native_wrong_model`, no answer, the time ran out at Enter, the call did not return): the detail says so in the sentence before it |
| the same, with `waiting_on_person` (text in the input box) | the same sentence, kept in the conversation as an `info` item and not shown as an error; the selection is put back as above | a notice, not an error |
| no answer at all (the runner, or its connection to the server, is gone) | no notice (it logs that no runner was reached); for a conversation bound to a host the previous selection is put back and the same generic 503 answers | only the generic sentence. The runner is built to answer within 14 s (shown with fakes only), so this means a lost runner or connection and not a slow one |
| a body that is not JSON or has no `detail` | the same notice with the status only: "the runner returned status <N>" | the status and nothing about the cause |

The server uses a refusal's `detail` and `waiting_on_person` and nothing else of it (not the status, which it only
prints; not the code). A body whose `error` is `claude_native_model_unsupported` would make the `PATCH` itself answer
400 with that detail and no notice; that code is named for another harness, and it is not used here.

The package's own Claude handler keeps to 18 s of the 20 (`_CLAUDE_CONTROL_BUDGET_S`). A scratch run of the package's own
`WSTunnelTransport` (which carries the server's requests to a host) did **not** apply a request's `timeout`: on that
transport neither the 20 s of the forward nor the 5 s of the runner's report of the model are enforced, so the runner
keeps its own deadlines and does not rely on them.

**Time.** The runner answers the page's model pick within **one deadline of 13 s from the request**, and by 14 s at the
very worst. The server asks 20 s from the `PATCH`, and a conversation that was asleep spends about 4 s waking up before the
runner sees the request (3.99 s in the second real run; 5 s are allowed for): 5 + 14 = 19 s, inside the wait. (The text before
this change had 14 s and 15 at the worst: 5 + 15 = 20 s left nothing, so a slow wake could be answered into a request that the
server had given up on.) Every step shares that one deadline and gets the smaller of its own limit and the time that is left:

| step | limit |
|---|---|
| the session's harness (a pick right after the first message of a conversation) | only when the runner cannot name it while a message or a turn of the conversation is in flight: looked at every 0.05 s for at most 3 s, **inside the same deadline** (the dispatch hands the moment it began to the handler, which counts its 13 s from there); then 503 `session_not_ready`. A harness that is known costs nothing |
| the catalog | at once when a catalog younger than 300 s is known (the page's model menu has, as a rule, just read it); otherwise `agy models` runs with the deadline less the 6 s the switch needs (7 s at the start), and one run is itself given up on after 12 s. A run that is not over then goes on in its thread and fills the cache for the next try |
| the session's labels (the server is asked which bridge the conversation uses) | at most 2 s, then "nothing was typed". An error, a refusal or a body that is not the labels is the same answer at once; a session that has no labels (an empty mapping, no `labels` key or `null`) is not an error: the conversation's own id then names the terminal |
| finding the terminal | `timeout_s` (5 s) or the time that is left |
| agy's prompt (a terminal that has just started) | the idle footer is waited for, looking every 0.2 s, up to `ready_timeout_s` (10 s) and never past the time that leaves 5.5 s for the rest (the list, the answer, the taking out): with the runner's 13 s up to 7.5 s from the request, less what the model list and the labels took; then 503 "still starting". A terminal that is ready costs nothing |
| typing | only when at least 5.5 s are left (1 s for the list, 2 s for agy's answer, 2.5 s for taking the text out), otherwise "Only <N> s were left ... nothing was typed" |
| the list | 5 s from the typing, or the time that is left less 2 s for the answer and 2.5 s for taking the text out; the pairs of keystrokes of step 4 are inside it (a pair sent at the end of it is looked at for up to 0.6 s, so the wait can run 0.3 s past it) |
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
person was answered without the switch** (the last resort at 14 s, or the request was cancelled) **and the thread then
ends with agy's confirmation** ("Model set to <name>"), the server is told the model all the same, once, when the
thread ends, so the page does not keep showing the model that the server put back. A thread that ends without the
confirmation (not confirmed, another model applied, an error) tells the server nothing: after "may still apply" the page
can show the previous model until the next turn (whose reader records the model that agy then runs) although agy may
already run the new one; that is as disclosed in the answer's own words. The worst case
is the deadline plus the grace, 14 s; each part is shown with fakes in section H of
`tests/omnigent-agy-model-switch-patch.sh` (a slow `agy models`, a slow terminal, a slow answer, a call that does not
return, every combination of a sweep of deadlines and terminal speeds), and the whole chain with the shipped constants
runs in real time there (a call that does not return is answered at 14 s, a slow list and a terminal that does not
answer end at 13 s, a terminal that never gets its idle footer is answered "still starting" at 7.5 s, one that gets it
after 2.5 s is switched, and a wake whose catalog is not loaded when the list is first drawn is switched after about 2.5 s,
by the pairs of keystrokes). The text of 2026-12-17 shared one 5 s deadline across all three waits, and listed the models with up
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
own nor this patch's result. One released text is the exception, and needs nothing done by hand:

- **Patched by kit 0.2.19** (the first release with this patch). The plugin does not install Omnigent again when only the
  kit changes, so such a host keeps the function as 0.2.19 inserted it. The patch knows that exact text by its SHA-256
  (`EARLIER_BRIDGE_FUNCTIONS`: `2e1bdd848bd758ccd04e1f58e73abba18cf8e3657d5e2432410275f468c65e98`, kit 0.2.19) and replaces it
  in its place; the result is the bytes that a patch of the release's own file gives (the table below). The other files are
  already this patch's result and are left as they are, `models.py` is the same file, and no `.orig` is written: the `.orig`
  files that the first run of 0.2.19 kept are still the release's own files. Any other text of the function is refused as
  before. Like every write of this patch, it happens at a start of Pi Web at which nothing runs from this Omnigent (an open
  conversation of a native terminal keeps it for a later start, "A running host"; `pi-agent doctor` says whether it is in
  place), and the host runs the new function from its next start on ("A running host"; the one restart of section 28 of `docs/OPERATIONS-GOTCHAS.md`).
  `tests/omnigent-agy-model-switch-patch.sh` builds that state from the function text that 0.2.19 inserted (a fixture of
  its own) and checks the bytes (alone, and on a host that the onboarding patch had patched first), that `--check` names
  `bridge.py` alone and writes nothing, that the `.orig` stays the release's own file, that the next run says "already
  patched", and that a text with one character changed is refused.

A host that a pre-release build or the test bed patched with another text is brought up to date in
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
| `runner/native_controls.py` | `3c103ab5861bf4ea27589920f163431e774415ad8ad835b00674d3f2c85a7428` | `474d7c26c048efa5d1bc4633f4ceff2e4d6241d5a9c075e0a5e897c766c71f16` |
| `runner/model_option_routes.py` | `20e81f8b15ac1f8113320f26d0caa167cb81d94d35444eb3f31875c652712180` | `64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972` |
| `host/connect.py` | `ddb95f53389f934a0da8864e726336fe4dbf305c32c16cc6f15e548b7b64e6e5` | `cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c` |
| `runner/app.py` | `17ee2990872e90ddcab355899018aacc20a0a23b7cf85d6382638ac9d9148871` | `4691e67fc7f54be559b5bb5bc5c6fb731034010fd8fe9b53bb237ef33fb6ac49` |
| `harnesses/antigravity_native/models.py` | (new file) | `50b86826bcee1db7ee4e3636f5a10f03287d840d94bbe600adb73ceb02aa1082` |
| `harnesses/antigravity_native/bridge.py` | `44995e47f0e39b4a83249cf9ab3c99c553d1eaea9add67e381c4aa162c41bd54` | `de2708667659bcfc971531374a3791fa8abf4c309a9258d167db5d559b3d6e4c` (this patch alone), `fc1dc43ea76170a41fd0c9ee86cda61ac57e42c03407f0fce879a5c26ad0cc35` (with the onboarding patch, in either order); the result of kit 0.2.19's patch (`cff87c74...` alone, `a5b60825...` with the onboarding patch) is brought to these bytes in place |

`runner/app.py` is also accepted in a second state, the one the instructions patch leaves (`c0cce42f...`, which becomes `c1ae1039...`
with this patch's change as well), and `c1ae1039...` counts as already patched ("Patches that change the same file" below).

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
**local copy of a 0.23.0 server's code** (the stock 0.23.0 package with a layer of that server's own laid over it, which
offers the model menu and its routes), on the loopback interface. The page's calls were **replayed over HTTP** from that
page's code (create a session, read its snapshot, `PATCH` a `model_override`, send a message, read the SSE stream):
**no real browser, no Mac and no real server were used**, so what "the page shows" below is the HTTP answer and the stream
items that the page renders, not a screen that anybody looked at. Of its 13 cases 12 passed:

- a conversation started the way the page starts it and a short turn answered (case 1); the model menu cold (that
  server's cold path after a restart: `[]` at first, the four rows 1.75 s later) and warm (the four rows of agy's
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

What that run did **not** show: the layout of agy's list for `/model <id>` was not kept verbatim (the second run below
kept it); how agy takes `/model` in the first seconds after its footer shows (see "What was assumed, not seen"); a real
browser; a Mac; another agy version.

**A second real run, 2026-12-18** (kit commit 4d3f10d, the text that the first change after the first run produced; AI agent,
not human-reviewed): the same arrangement as the first (a scratch tree, real agy 1.5.25 in real tmux, a host started the way
the plugin starts it with the kit's five patches, a local copy of a 0.23.0 server's code on the loopback interface, the page's
calls replayed over HTTP; no real browser, no Mac, no real server). It passed a conversation started and a short turn
answered; picks of Low, Medium and XHigh on an idle agy (HTTP 200 in 0.57 to 1.2 s, the stricter reading of the list accepted
the real list every time, the next turn ran on the new model); a pick while a turn runs (the runner answered 409 `session_busy`,
the page got the server's 503 and a notice after 0.06 s, nothing was typed, the turn finished, the server's model was rolled
back); a pick with unsent text in the box (the runner answered 409 `antigravity_native_input_not_empty`, the page got the
server's 503 after 1.2 s, the text was there once, neither lost nor sent, no `/model` typed); a pick and a message sent at almost the same time, 7 rounds at offsets of 0 to 300 ms
(every message arrived once and was answered, the box was empty and no list open afterwards, every 200 was a real switch and
every refusal left the old model on both sides; **7 rounds are not exhaustive**); and the way back to the starting model.
**It failed on a pick on a conversation that was asleep, 0 of 5**: the runner had the request 3.99 s after the `PATCH`
(the wake), agy's idle footer was seen 0.55 s later, the command was typed 0.33 s after that and agy's list read "No
matches", unchanged for 4.9 s; the runner answered 503 `antigravity_native_picker_not_shown` (the box
was cleaned, nothing submitted) and the page got the server's generic 503, 8.7 to 9.9 s after the `PATCH` (five times: two
host restarts, three stopped conversations); the same pick repeated right after was answered 200 in 0.58 s, and once 51 s
later in 0.63 s. Of eight unaided attempts
the list refreshed on its own once, 0.1 to 0.2 s too late. Two experiments in scratch copies (not this code): a list wait
of 9 s instead of 5 failed 3 of 3, and one extra pair of keystrokes (Backspace and the id's last character, sent by hand
through a separate tmux socket) 1.0 s or 2.5 s after the empty list appeared made the same pick succeed 2 of 2, answered
0.4 s after the keys: agy had loaded its catalog by then and reads its list again only on a key. That is what step 4's pair
of keystrokes is for. The run also **captured the list** for `/model <id>` (layouts below; `[rule x80]` is a row of 80
rule glyphs), which is what the fake terminal is built from:

```
A  typed "/model gemini-4-hyd"
   [rule x80]
   > /model gemini-4-hyd
   [rule x80]
   > Gemini 4 Hydrogen (High)    gemini-4-hydrogen-high
     Gemini 4 Hydrogen (XHigh)   gemini-4-hydrogen-xhigh
     Gemini 4 Hydrogen (Medium)  gemini-4-hydrogen-medium
     Gemini 4 Hydrogen (Low)     gemini-4-hydrogen-low
   (blank row)
     ↑/↓ Navigate · enter Select · tab Complete
   (footer: only "Gemini 4 Hydrogen · high", at the right; no "? for shortcuts" while a list is open)
B  typed "/model gemini-4-hydrogen-low": the same, with the box "> /model gemini-4-hydrogen-low" and one row,
   "> Gemini 4 Hydrogen (Low)     gemini-4-hydrogen-low", then the blank row, the key hint and the footer
C  after Home and kill-to-end: [rule x80] / ">" / [rule x80] / "? for shortcuts ... Gemini 4 Hydrogen · high"
D  right after a wake, typed "/model gemini-4-hydrogen-medium":
   [rule x80]
   > /model gemini-4-hydrogen-medium
   [rule x80]
      No matches
   (blank row)
     ↑/↓ Navigate · enter Select · tab Complete
   (the footer with only the model)
E  typed "/mod": the first-level slash menu, "> /model   Set a model, or run a single prompt on ano..." and the other slash rows
```
Escape was not needed to close the list in the capture run: after Home and kill-to-end (two separate `send-keys`) no "enter Select"
was left on the screen.

**The changes since the first real run** (2026-12-18; AI-written, not human-reviewed). After the first run: the wait for the
prompt, the refusal while a message is being delivered, the failed labels lookup as an answer of its own, the mirroring of a
switch that was confirmed after the request had been answered, and the reading of every row under the box. After the second:
the pair of keystrokes that makes agy read an empty list again, agy's own answer taken as soon as it is seen, the box found at
the composer, the runner asked again by the thread that types (right before the typing, at every look at the list, before every
pair and right before Enter), and the runner's deadline of 13 s instead of 14. All of it has been run **only against fakes** and
the real package's code, not against a real agy, a test bed, a server or a Mac, and the wake case that failed was not repeated
on a real agy with this code. Section H of `tests/omnigent-agy-model-switch-patch.sh` drives it: the function on a fake clock
(222 scenarios, among them a terminal that is slow to advertise, a terminal that is still starting (a blank pane, only the
header, the header and one rule, the box without its footer, the footer after 0.7, 1.2, 2.5, 7 and 8 s), a list and an answer
that come late, a tmux call that hangs at the first call, at the typing, at Enter and at every look, lists with blank rows,
headings and doubled rows; screens drawn from the captured layouts, a list that reads "No matches" until a key arrives (the
catalog loads after 0.5 to 4 s, or never), a pair of keystrokes that goes wrong (the character lost, another one, Backspace
deleting two, a character that arrives 0.3 or 1 s late); an answer that is taken while agy stays busy, and a stale one that
never is; the borders of a table or a code block above a box that is not drawn yet; a runner that finds a message or a turn
before the typing, while the list is waited for, before a pair and before Enter, a box that a delivery has taken over, and a
check that raises; a sweep of 3240 combinations of deadline, terminal, footer delay and tmux speed, and a sweep of 7200
combinations of deadline, footer, catalog, keystroke faults, tmux speed and a runner that finds a message or a turn at some
moment (the keys must be the command, whole pairs, then Enter or the clean-up and nothing else; Enter only with the command in
the box and the requested row highlighted; the runner looked at right before every pair and before Enter), none of which may
end after the deadline, give a reason that is not true of what was typed, or leave text in the box without saying so; the text
of 2026-12-17 is caught by 140 of the 222 and by the sweep); the handler (194 answers in 67 scenarios and four
whole-chain runs: the handler together with the real function on fake terminals, with the shipped constants, with a terminal
that starts after 2.5 s or never, with a wake whose catalog is not loaded, and with a message that comes in after the command
was typed; in section I the same on the real 0.23.0 package); `models.py` against a fake `agy models` (the 300 s catalog, single
flight with five callers, a caller that runs out of time while the run goes on, a failure shared by three callers and not
cached, a stale run, no thread). The recovery for a host that was patched by hand (below) is built and followed in section D
of the same script. The pair of keystrokes was also run against a real tmux 3.4 (a scratch server, bash standing in for agy's
box, ids that end in a letter, a digit, `.`, `_`, `:`, `/` and `-`): the text was the same afterwards in every case. That says
nothing about agy.

By hand, in scratch trees, not part of CI: the scenarios of the first of those changes were run over the function and the handler of the
candidate before it (commit 4177797) and fail there: 28 scenarios of the function (the footer that comes late is refused as
busy, the list with a blank row after each row gets Enter pressed and the fake agy applies the other model, a heading or
a doubled row is accepted), and 57 failed checks of the handler's run (a failed labels lookup answered with a guess at the
terminal, a message that is waiting not refused, a switch that was confirmed after the request ended never mirrored).
Earlier, when the tests were written: 20 deliberate changes to the function and 9 to the handler, then 18 to the function
(17 caught; the one that survived removes a clamp that keeps a negative number out of a message and cannot be reached by
a terminal), 13 to the handler (13 caught) and 12 to `models.py` (12 caught, after two checks were added for a cache hit
that handed out the cached rows themselves and for an `agy models` limit of 60 s instead of 12 s, which the first run did
not catch; one more for the function, typing allowed to use the 2.5 s kept for taking the text out, was added the same
way). For the changes after the second run, 16 deliberate changes to the new text of the function were run in scratch copies (the pair never sent; sent without looking at the box afterwards; sent while no list is open; sent while the box does not read the command; sent at every look instead of every 0.8 s; the old search for the box, any two rule-like rows; no look of the runner before the typing, at the top of each look, before a pair, before Enter, or after a box that did not settle; a box that a delivery has taken over cleared all the same; agy's answer waited for until agy is idle again; an answer from before Enter counted; a turn reported as a message; a garbled box not cleaned) and all 16 were caught, 14 by the scenarios alone and 2 (the pair at every look, the garbled box left in place) also by the sweep of 7200 combinations; 5 to the handler (the runner's check not handed to the function, handed over as a constant, the budget back at 14 s, a turn told as a message, a waiting message not seen) and all 5 were caught. The changes of that round were not otherwise mutated one by one.

**A third real run** (2026-12-18 into 19; AI agent, not human-reviewed; the same arrangement as the first two, on the text of the changes
since the first run). It showed the pair of keystrokes that makes agy read its empty list again working on a real agy (4 of 4), and it found
two faults, which the text of 2026-12-19 corrects: **the first pick on a conversation that was woken and had a history was refused as
busy 11 times out of 12** (the runner took the replay of the history for a running turn), and **a pick about 0.1 s after the first message of a new
conversation was answered 200 with nothing typed, 3 times** (the runner could not name the conversation's harness for a moment, and the
release answers that with the bodyless 204 that the server takes as "applied"). The causes and the fixes are in "The runner's look" and
"A pick right after the first message of a conversation" above.

**The changes after the third run** (2026-12-19; AI-written, not human-reviewed): the handler no longer reads the table of the terminal's reported
status; a function that waits for the session's harness (`_antigravity_harness_for_model_change`) and the lines in `app.py` that call it (a new hunk,
with its own version gate and diff: `tests/fixtures/omnigent-0.23.0/app.py.model-switch.diff` for the release's file and `...after-instructions.diff` for the
file that the instructions patch leaves; the result hashes are in the table above and pinned in the apply and the composition tests); and a `started` argument that makes the
handler's deadline count from the dispatch. Section H of `tests/omnigent-agy-model-switch-patch.sh` shows them with fakes, and the suite now ends with
84 passed (it was 83): the handler's run is 250 answers in 94 scenarios and four whole-chain runs (it was 194 in 67), among them, for F1, a
status table that says `running` before the request or flips `running`, `idle`, `waiting` while the command is typed (the whole chain
on the real clock with a fake terminal: switched, Enter pressed, the model applied), the same replay with a message that is being delivered right
after the command was typed (refused for the message, Enter not pressed, the command taken out), the same replay with a turn that the runner
starts to drive (refused as busy), and agy's working marker with an empty runner table (refused before anything is typed); for F2, a harness that
is known at once (also with a turn in flight), one that appears after one poll, one that appears after 0.3 s for each of the three signs of "in flight" (a turn, a
queued message, a place in the ingest line), another harness that appears (returned as it is), one that never appears, or whose turn ends first (503
`session_not_ready` after the wait, logged, nothing asked of the terminal, the catalog, the labels or the server), a message that is served during the wait (the wait goes on), nothing in
flight, also with every place served and with a message in flight in another conversation (the release's own answer, no wait), the handler's deadline counted from the
dispatch, and the symtable and grep checks of section G that the names resolve and that `app.py`'s dispatch calls the function and passes `started`. **Nineteen deliberate changes** were run in scratch copies of the patched files against those checks (the
scripts cut out of the suite): reading the status table again; ignoring the turn slot, the queued messages or the ingest line (each alone); no wait for the
harness, a wait of 30 s, a helper that never reads the harness again, that waits when nothing is in flight, or that does not count the ingest
line as "in flight"; an unknown harness answered with the release's `(None, None)`, with a 200 or with another error code; a handler that ignores
`started` or trusts one from the future; `app.py` without the call, without its unpacking, without `started`, or with the refusal dropped; the function left out of the controls. All 19
were caught (15 by the handler's run alone, one by it and the two name checks, one by the name check and the grep, one by those three, one by the
grep alone), and the unchanged files pass the same checks.

**A fourth real run, 2026-12-19** (AI agent, not human-reviewed; this text). The arrangement of the earlier runs: real agy 1.5.25 (the
pinned binary, copied into a scratch folder with its automatic update off) in real tmux sockets of its own, a host started the way the plugin starts it in a
scratch environment built from the kit's hash-locked requirements with the kit's five patches applied, a local copy of a 0.23.0
server's code on the loopback interface (no authentication, telemetry and update checks off, its database in the scratch folder), and the
page's calls replayed over HTTP; no real browser, no Mac, no real server. **The provider refused every turn, so no turn could run on a model: every turn
failed at once, and the history of a conversation here is that of turns that failed.** Results:

| | text before 2026-12-19 (the control: the earlier files put back, host restarted) | this text |
|---|---|---|
| the first pick right after a turn that failed (agy idle, the runner's status table at `running`) | **refused: 503 after 0.14 s, nothing typed** | switched: 200 in 1.03 s |
| a wake that resumed the conversation (its own history, or an older real conversation of 3 turns copied in) | switched 2 of 2 (4.07 and 5.22 s after the request) | switched 4 of 4 (6.25 and 6.83 s after `stop_session`; 5.52 and 5.72 s after a restart of the host) |
| a wake that started afresh (the 20 s wait for a catalog) | switched 3 of 3 (22.91 to 24.19 s) | switched 1 of 1 (23.49 s, after `stop_session`) |
| the wake and the pick of a conversation with a history, in all | 5 of 5 switched (the replay did not get in the way of the typing) | 5 of 5 switched, and 6 of 6 with the pick after a failed turn |
| a pick while agy ran a command of its own (agy's bash mode, typed by hand: the runner's tables know nothing of it) | not run | refused 3 of 3 (503 after 0.1, 0.1 and 1.46 s, nothing typed, the box left alone, footer and server unchanged); the same pick once agy was idle again (25 s after the command was started): switched, 200 in 0.63 s |
| a pick 50 to 150 ms after the first message of a new conversation (9 picks) | 6 picks: **2 answered 200 in 0.15 s with nothing typed**, the server's selection changed and the footer did not; the 4 others refused honestly | **9 of 9 refused honestly**: 503 after 0.08 to 0.16 s, nothing typed, the old model in the footer and on the server, the notice carrying the runner's text; in 5 of the 9 the runner waited 0.05 to 0.06 s for the harness and went on |
| a pick on an idle agy, and the way back to the starting model | not run | 200 in 0.6 s (Helium medium) and 200 in 0.59 s (the starting model; footer and the server's selection agree) |

Not repeated on a real agy, and disclosed: the wake cases with a resume were set up by hand, because the reader of this test bed never adopted
the conversation of a turn that had failed (its id was not recorded, so a wake started afresh): the id of the conversation's own first lifetime
was set with a `PATCH` of `external_session_id`, or an older real conversation was copied into the session's agy folder, only so that the wake resumes; **the overlap of the
reader's replay with the typing, which the third run met, was not reproduced** in this arrangement (agy's footer comes 3 to 5 s after a wake, the reader binds
about 0.1 s after the terminal is created, long before the typing, and no status edge reached the stream while the command was typed), so what the
real agy shows for F1 is the stale `running` after a failed turn, and the replay itself is shown by fakes. The 3 s limit, that is the
`session_not_ready` answer, was not reached on a real agy (see above); an agy approval prompt was not produced; no turn ran on a model, so the marker of a long working
turn was only made by agy's bash mode typed by hand (in a session that has a history; in a fresh one the command returns at once and draws no marker). On this text 21 picks were sent in the
cases of the table (9 switched, 12 refused: 3 for agy's own command and 9 right after the first message), on the text before it 12: counts of what was tried, not a rate. After every pick the footer of
agy's pane and the server's selection were read, and on this text they agreed each time (on the text before it they did not in the 2 picks that were answered 200 for nothing).


**Round 6 of the model switch (F4), 2026-12-19.** A test of the series on the text of the round before found that a pick failed with "did not show the
requested model choice" when agy's list spelled a model's name otherwise than `agy models` did (`Gemini 4 Hydrogen (High)` against `Gemini Hydrogen (High)`): the row was on
the screen, highlighted and right, and it was not recognised, because the text required it to carry the catalog's name. What changed: **the id is the key** (step 4: a row is the
requested one when its last field is exactly the id, with something in front of it; the name is not compared; whatever agy draws under the box is its list); **agy's answer is accepted
in either spelling** (step 5: the catalog's name, and the name that the highlighted row carried when Enter was pressed; a stale row never counts, and neither does the name of a row that
was not the selected one); and **a wait that ends with a row of exactly the id on the screen answers with what kept Enter from being pressed** (the box did not read the command:
`antigravity_native_input_changed`; no key hint of an open list: the new `antigravity_native_list_not_open`; another row highlighted: `antigravity_native_model_not_selected`) and says
"did not show" only when no such row is there. Checked with the fake terminal of section H of `tests/omnigent-agy-model-switch-patch.sh` (84 passed, as before; 245 scenarios of the
function and the two sweeps of 3240 and 7200 combinations, which also run on the real 0.23.0 package in section I): the list's name against the catalog's both ways and with a third
spelling, the answer in either spelling and in the one of a row that was not selected (refused), "already set" in both, a longer answer and an answer wrapped at 38 columns, an id that is the
start or the end of another id, a row with something after the id, another row with the right name, a transcript row that quotes the id with a list that reads "No matches" (and the same
with the list drawn), the layout of the real list with a differing catalog name, the empty list that is read again, the box changed while the row is highlighted, and the key hint missing
with differing names. The new scenarios fail on the text of the round before (they reproduce F4: "did not show ... no command was submitted"). **Twenty deliberate changes** were run in
scratch copies of the patched file against those checks (the script cut out of the suite; the mutants are not in the repository): the name required again; the id only at the end of the row
or only at the start of the last field; a line that holds only the id taken for a row; the list's name not taken for agy's answer; any answer taken for the model's, or one that only has
to start with the name; the old guard for the rows under the box; the wait ending as "not shown" whatever is on the screen; no `input_changed` or no `list_not_open` for a row on the screen;
Enter without the key hint, for a row that is not highlighted, or with a box that does not read the command; a stale answer counted; the box's own row taken for a row of the list; the whole
row (the id too) taken for the name; the name of any listed row taken for agy's answer; the box check dropped from the end of the wait; `row_not_selected` lost. All 20 were caught, each by
1 to 21 of the checks of the run.

**A fifth real run, 2026-12-19** (AI agent, not human-reviewed; this text). The arrangement of the fourth run: real agy 1.5.25 (the pinned binary, copied into a scratch folder with its
automatic update off, the copy checked by its sha256 before and after) in real tmux sockets of its own; a host started the way the plugin starts it, in a scratch environment built from
the kit's hash-locked requirements with the kit's five patches applied with `--strict` (the result of `bridge.py` was the pinned one); a local copy of a 0.23.0 server's code on the
loopback interface (no authentication, telemetry and update checks off, its database in the scratch folder); the page's calls replayed over HTTP (a `GET` of the session, as the page does when it opens one, and at once the `PATCH` of
`model_override`, whose arrival wakes a conversation that is asleep, so its answer includes the wake); no real browser, no Mac, no real server. **The provider still refused every turn, so no turn
could run on a model: the one message that gave the conversation its history ended at once with the provider's refusal.** One addition to the earlier arrangement: the copy of agy was started
through a wrapper of the test bed that changed nothing but the output of `agy models`, and only when a file said so (`Gemini 4 Hydrogen (X)`, or `Model Hydrogen - tier X`, in place
of `Gemini Hydrogen (X)`); agy's own list and its answers were never touched, and the ids are the real ones. The host's keys were read from a shim in front of tmux (every `send-keys`
with the time), and agy's screen was sampled every 150 ms for the first 12 picks and every 60 ms after that. Every wake started a new agy for the conversation: the runner's log says
`resume=True` for each of the 26 starts after the first, and the 19 list screens that were kept all show the conversation's earlier message above the box.

| case (every pick answered `200` and left the footer and the server's selection on the requested model, 27 of 27) | this text | the text of the round before (the control, put back on a host restarted for it) |
|---|---|---|
| the first action on a conversation with a history that was asleep (`stop_session` and 2.5 to 6 s, or a restart of the host after it), agy's names as they are | 13 of 13 switched in 4.2 to 4.7 s from the request (the wake included): 9 on Hydrogen models, 4 on Helium ones; the command typed once, Enter pressed once; 2 needed the one pair of keystrokes of the empty list | not run |
| the same, with `agy models` made to say `Gemini 4 Hydrogen (X)` while agy's list said `Gemini Hydrogen (X)` | 5 of 5 switched in 4.0 to 4.7 s (4 after `stop_session`, 1 after a restart of the host; 3 needed the pair) | **0 of 3**: 503 after 8.6 to 12.6 s, five pairs of keystrokes each, then the command taken out; nothing submitted, the server's selection unchanged |
| the same, with `agy models` made to say `Model Hydrogen - tier X` / `Model Helium - tier X` | 4 of 4 switched in 4.7 to 5.2 s (2 Hydrogen, 2 Helium; 2 needed the pair) | not run |
| a pick on an idle agy, one tier at a time (Hydrogen high, xhigh, medium, low), agy's names as they are | 4 of 4 switched: 2.2 s (the catalog cold) and 0.6 s three times | not run |
| the model that is already set (catalog spelled differently) | 200 in 0.6 s, agy's answer named the model in the spelling of its list | not run |
| the way back to the starting model (Helium high), after a restart of the host and a `stop_session`: one of the 22 first actions on a woken conversation counted above, shown on its own (not a pick of its own: the rows above add up to the 27) | 200 in 4.3 s; footer `Gemini Helium · high`, the server's selection `gemini-helium-high` | not run |

Counting the wakes together: **22 of 22 first actions on a woken conversation switched on the first try** (16 on Hydrogen models, 6 on Helium ones; 7 of them needed the one pair of keystrokes,
which is the empty list of step 4 and not a failure). **Which spelling agy showed.** `agy models` printed `Gemini Hydrogen (High|XHigh|Medium|Low)` and `Gemini Helium (...)` for all eight models in the
17 picks made with agy's own names, and agy's list printed the same on the rows that the sampler caught (12 of the 17: the list is on the screen for a fraction of a second); agy's answer was
`Model set to Gemini Hydrogen (...)` or `Gemini Helium (...)`, and its footer `Gemini Hydrogen · <tier>`: **no `4` anywhere**. The captures of the earlier test bed and the test that found
F4 had `Gemini 4 Hydrogen (...)` in agy's list, and the binary is the same, so the spelling is served with the account's model list and changes with it, which is the reason for keying a row
on its id. In the 10 picks with the catalog's spelling changed by the wrapper, agy's list still read `Gemini Hydrogen (...)` (caught in 9 of 10) and its answer did too (10 of 10): **agy's
answer follows the spelling of its list**, which is the reason for step 5's second name. Without the wrapper the case of the other test (a list and a catalog that disagree) did not occur
by itself in this run; what the 3 failures of the control and the 9 picks of this text show is the fix for it made on purpose, not how often it happens.

Not tried, and disclosed: a turn that really runs on a model (the provider refused every turn); the replay of a long history that overlaps the typing (the history was one failed turn); a real browser, a Mac,
a real server; a host that `install.sh` installed; other agy versions; the control only in the case of `Gemini 4 Hydrogen (X)` (not with the third spelling, and not with agy's own names);
the failure paths of this change (`list_not_open`, `input_changed` with a row on the screen: agy never drew what they need), which are shown with the fake terminal only. agy wrote its own
files into the account folder that the scratch `HOME` links to, which the arrangement needs (60 log files, its conversation-summaries database, an onboarding cache file and a
refresh of its login token); nothing else outside the scratch folder was written, and the scratch folder was removed afterwards.

**A message that is being delivered.** Omnigent types every message into the same terminal, under its own lock in the
harness process, which the runner's handler does not share. A message takes a place in the runner's ingest line first (so
the runner counts as busy from that moment, through the delivery), and then Omnigent clears the box (`C-a`, `C-k`), pastes the
text and presses Enter. The handler therefore refuses with 409 `antigravity_native_message_pending` when the runner's queue for
the conversation holds a message or a message has a place in the ingest line that is not served yet (which is also true while
the message is being typed), and looks again right before the thread that types starts. The thread then **asks the runner
again itself** (`idle_check`, a read of the runner's tables): right before it types the command, at every look at the list
(every 0.2 s), right before every pair of keystrokes of step 4, and right before Enter. A message found at any of those
moments is answered 409 `antigravity_native_message_pending` (a turn: `session_busy`), nothing typed if it was before the
typing, and otherwise with Enter not pressed and the command taken out of the box first; when the box no longer holds the
command (a delivery has cleared it and filled it), that box is not ours and is **left alone**, and the answer says so. What
is left, the real window: a message whose place in the ingest line is taken in the milliseconds between a look of the runner
and the keystroke it guards (one tmux call), so that its paste and the switch's keys can still spoil each other: the switch
then ends with "did not show" or "did not read the command", or a message is delivered with a stray character (the last
character of the id) in front of or inside it; a delivery that pastes while the switch is taking its command out (two keys,
then a look for up to 1.5 s, and a second go when the box is not empty, which would clear the pasted message as well); and
anything that does not go through the runner's ingest line, such as a person typing into the terminal or another delivery
path. Omnigent's own delivery clears a leftover draft before it
pastes, so a command that is still in the box when a message arrives is cleared by it, not pasted into. It is rare, not
measured, and was not reproduced: the second real run fired 7 rounds of a pick and a message at offsets of 0 to 300 ms, none of
which lost a message or left stray text (7 rounds are not exhaustive, and that was the text before the thread asked again).
Closing the window completely would mean holding the ingest line for the length of a switch, which this patch does not do.
The change of the runner's look (next paragraph) leaves this window as it was: the reads of the message buffers and of the
ingest line are the same ones, in the same places (the handler, and the thread's `idle_check` before the typing, at every look,
before every pair of keystrokes and before Enter), and the checks of the handler that show them (a message only in the buffer, only in the
ingest line, both, and at each of those moments) were run against deliberate changes: dropping the read of the buffer, of the ingest line or of the turn
slot is caught (3 of 3), and so is reading the status table again (see "What was checked"). On a real agy the fourth real run
sent 9 picks 50 to 150 ms after the first message of a new conversation, that is, while that message was being delivered (Omnigent's
delivery cleared the box 0.18 to 0.2 s after the message came in, pasted at 0.23 to 0.26 s and pressed Enter at 0.50 to 0.53 s): none
was answered 200, none typed anything, and each left the old model in the terminal and on the server, with the runner's own text ("A
message for this conversation is being delivered ..." or "Wait until Antigravity is idle ...") in the notice. **The gap after the
delivery** was looked at too: whether, between the moment the delivery ends (the composer is empty again) and the moment agy draws its working marker, a screen exists that shows
an empty composer, the idle footer and no marker, which would let a pick through if the runner's tables also said free. In 3
deliveries on a real agy, the pane sampled every 20 to 25 ms, the composer was seen empty 521, 549 and 545 ms after the message came in and the
working marker was **already on that same first screen** (no screen with the empty composer and the idle footer without the marker, 0 of 3);
the marker stayed on the screen for 402, 422 and 221 ms (the provider refused every turn at once, so each was short). That
is 3 deliveries measured by a sampler with an interval of 20 to 25 ms: a window shorter than the interval would not be seen, and a
turn that really runs on a model was not measured.
Do not change the model while a message is being sent.

**The runner's look.** Before it types, and again at every step of the thread that types, the handler asks the runner what the
runner itself knows: does it drive a turn of this conversation (`_active_turns`), is a message being delivered or waiting (the
runner's message queue, and a place in its ingest line that is not served yet)? It does **not** read the runner's table of the
terminal's reported status (`_native_pane_status`: `running` or `waiting`), which the text before 2026-12-19 also took for busy. That
table is written by the conversation's reader, and it is wrong for this purpose in two ways. After a conversation is woken the reader
replays its history and publishes a `running` and an `idle` edge for every turn that history holds, and a replayed edge looks like a
live one: the third real run had the first pick on a woken conversation that had a history refused as busy 11 times out of 12
(the refusal came at once and nothing was typed). And a turn that fails (agy answers with an
error and is idle again) can leave the status at `running` for as long as the runner lives: the fourth real run's control, the text
before this change on a real agy, refused a pick right after such a turn in 0.14 s with nothing typed, although agy was idle.
Whether agy works **now** is on its screen, and `inject_model_command` reads it **once**: the working marker ("esc to cancel") anywhere on the
pane is refused as busy before anything is typed (step 2, in its wait for the footer). After the typing the thread does **not** read the marker
again. What it asks again at every step (right before it types, at every look at the list, before every pair of keystrokes and right before
Enter) is the **runner's tables**: a turn that the runner starts to drive, or a message that it takes in, is in the tables that are still read.

Three fixes were possible: (1) tell a replayed edge from a live one in the reader, (2) wait for the replay to end, (3) stop reading the
table. (1) means changing the reader, which is not a file of this patch, and the stale status after a failed turn would remain; (2) needs a
moment that says the replay is over, which nothing in the runner gives, and would put a wait in front of every pick; (3) is a
deletion that removes both faults at their root and loses nothing that agy's screen gives at the moment it is read. This patch does (3). What it gives
up, said plainly: **agy's own approvals and questions.** A status of `waiting` (agy asks for an approval) was refused as busy at once;
now, if agy's screen shows neither the working marker nor the idle footer, the pick ends at the wait for the footer of step 2 with 503
`antigravity_native_not_ready` ("still starting") after up to 7.5 s from the request, nothing typed. That follows from the rules of step 2 and was
run against fakes only: what agy draws for an approval was not seen. A **working agy that shows no marker** would be a gap as well; none was met (the
measurement above is the one that looked). And **agy's own turn that starts after its footer was read and before Enter**: the marker is read once, before
the typing, and the runner's tables know nothing of a turn that agy starts by itself (the end of a command of its own, a queue of its own). If such a turn
starts between that read and Enter, nothing in the thread notices it (the box and the list are read, the runner's tables are asked, nothing more), so the
command is typed, and Enter pressed, into an agy that has begun to work. What agy does with `/model` then was not tried. The window is the length of the
typing and the wait for the list (0.6 s for a pick on an idle agy in the real runs, up to the 5 s of the wait when the list is slow): a window of the same kind as the one
that the runner's ingest line leaves ("A message that is being delivered"), and it was not seen.

**A pick right after the first message of a conversation.** When the first message of a conversation reaches the runner, the runner
notices the agent's revision ("agent ... changed ...; resetting session caches" in its log, about 35 ms after the message came in), drops its
cache of the session's spec and reads it again; for 0.05 to 0.25 s it cannot name the session's harness. The release dispatches a
`model_change` on that name, and with no name it falls through to a bodyless 204, which the server takes as "applied" (it takes any
2xx so): nothing was typed, the server kept the new selection, and the page showed a model that the terminal did not run. The third
real run saw it 3 times (a pick about 0.1 s after the first message: 200 and nothing typed), and the fourth, on the text before this
change, 2 times out of 6 (HTTP 200 in 0.15 s, nothing typed, the server's selection changed, the footer unchanged).

The patch asks for the harness through a function of its own, `_antigravity_harness_for_model_change`, when the dispatch finds none
(a few lines in `app.py`, with their own gate and diff, pinned in the apply and composition tests). It returns the harness at once
when it is known. When it is not known and a message or a turn of the session is in flight (the same three tables as above), it looks
every 0.05 s for at most 3 s, **inside the handler's 13 s**, and goes on with the harness it gets (the runner's log says how long it
waited); if the harness is still unknown after 3 s the answer is 503 `session_not_ready` with a plain detail, which the server takes as
"not applied" like the 503 of any refusal (it puts the old model back and shows the notice). With nothing in flight the answer is the
release's own (no harness, nothing to ask: 204). That closes the window that **a message** makes, which is in flight for its whole length, and
only that one. **A known limit of 0.2.19, still open in 0.2.20,** is the other window in which the runner cannot name the harness with nothing in flight: after an MCP server
was added to, replaced in or deleted from a session's agent, the server asks the runner to reset that session's agent cache
(`POST /v1/sessions/{id}/agent-cache/reset`), the runner drops its cache of the session's spec (and the harness override), and `_session_harness_name`
returns `None` until the spec is read again (by the next turn, or by any call that resolves it). A pick that comes in after such a reset, with no message
or turn in flight, keeps the release's own answer: a bodyless 204, which the server takes as "applied", nothing typed, the selection changed on the server and
not in the terminal. It was read in the code of the 0.23.0 package (the route in `runner/app.py`, the server's call in `server/routes/session_mcp_servers.py`)
and not tried on a real agy or a real server; 0.2.20 does not change it (it was left to a later release). The function does not ask which harness it is: whatever appears is returned and the dispatch goes
on to that harness's own handler, so a native session of another harness that is in the same window gets the same wait, or the same 503, in place of the bodyless 204. On a real agy the runner waited for the harness 5 times out of 9 picks 50
to 150 ms after the first message (0.05 to 0.06 s each time) and went on with it every time; the 3 s limit was never reached there, so
`session_not_ready` is shown with fakes only.

**Not done.** A real browser and a Mac (the page's calls were replayed over HTTP, so the picker's own state and the
notice were read from the page's code and not seen); **a turn that really runs on a model** (in the fourth real run the provider refused every turn
at once, so a long working marker was only made by agy's bash mode typed by hand, and the race of a pick and a message sent at almost the same time
was not repeated since the early acceptance of agy's answer); **the replay of a long history overlapping the typing**, which the third run met and the
fourth could not reproduce (the fix is shown by fakes and by the stale status after a failed turn, see "A fourth real run"); a wake that resumed its
conversation without the test bed's help (the id to resume was set by hand); `session_not_ready` on a real agy (the window lasts 0.05 to 0.25 s, the
runner waited for it 5 times and went on every time, so the 3 s limit was never reached); an approval prompt of agy (see "The runner's look"); a catalog that takes longer than
the 5 s of the wait to load, and a pick in the first seconds after agy's footer shows (the two picks of the second run that were taken that early were
given their key by hand, not by this code); a real agy that is slow to start (the
wait is at most 7.5 s from the request with the runner's 13 s, and a slower start ends with "still starting"); other agy versions; a host that `install.sh` installed (the real run applied the patches
to a scratch environment); **the window after an agent reset**, a pick that comes in after the server had the runner reset a session's agent cache, with nothing in flight,
keeps the release's own 204 (above, "A pick right after the first message of a conversation": read in the code, not tried); **a list that spells a name otherwise than `agy models`
on its own**: the fifth real run made it with a wrapper, and agy's list and `agy models` agreed in its 17 unaided picks. The web page: no Omnigent page has a model menu for Antigravity in the packages read, so the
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
backports that to 0.23.0, so that a host that runs 0.23.0 delivers the instructions without waiting for 0.24.0. From 0.24.0 on it is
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
| `harnesses/antigravity_native/bridge.py` | onboarding, model-switch, instructions | the release's own; any subset of the three. The function the model-switch patch adds and the one the instructions patch adds go in at different anchors, the onboarding patch changes a helper and a condition: any order ends in `b8bdda5d...` |
| `runner/app.py` | model-switch, instructions | stock `17ee2990...`; model-switch only `4691e67f...`; instructions only `c0cce42f...`; both `c1ae1039...` |

Both patches that gate `app.py` by its SHA-256 know all four states: the instructions patch maps `17ee2990 -> c0cce42f` and
`4691e67f -> c1ae1039`, the model-switch patch maps `17ee2990 -> 4691e67f` (`GATED`) and `c0cce42f -> c1ae1039` (`ALSO_GATED`,
with the diff for the line numbers of that text, which is `tests/fixtures/omnigent-0.23.0/app.py.model-switch.after-instructions.diff`),
and takes `c1ae1039` as "already patched". The first draft of the instructions patch knew the model-switch patch's result, but the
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
| `tests/omnigent-agy-model-switch-patch.sh` | the fixtures and the patch's tables · the apply (six files, `.orig`, modes, hard links, `--check`, idempotence) · both application orders with the onboarding patch · every guard (changed files, foreign `models.py`, another `inject_model_command`, anchor, missing helper, other versions) and the recovery of a host that was patched by hand (the state of the 0.23.0 test bed of 2026-12-17: refused, and patched after the steps of "Upgrading a host that has the earlier text") · write failures and planted names · concurrent runs · the scope guard · `inject_model_command` against a fake agy terminal on a fake clock (the box before the command with hints wrapped over rows and text, a terminal that is still starting (the wait for the idle footer), the highlighted row and the reading of every row under the box, the model named in agy's answer, the waits, the deadline (a slow terminal, a slow list, a slow answer, a hung tmux, a sweep of 3240 combinations), the list that is empty after a wake and the pair of keystrokes that makes agy read it again (and what goes wrong with it), agy's answer taken as soon as it is seen, the box found at the composer, the runner asked again before every key that matters (with a sweep of 7200 combinations over those), clearing on every failure; the text of 2026-12-17, kept in `tests/fixtures/agy-inject-model-command.2026-12-17.py`, is the control) · the runner's handler (the one deadline, the shared catalog, the labels lookup that fails or is empty, the refusal while a message is being delivered (also by the thread that types), the answer before the server is told and the mirroring of a switch that was confirmed late, one change at a time, reason, status, code, `waiting_on_person`, the generic answer for everything else, a status table that a replay of the history fills (never read: the first pick still switches), the wait for the session's harness when a pick comes in while the first message is taken in (a harness that appears, one that does not: 503 `session_not_ready`, nothing in flight: the release's own answer, the deadline counted from the dispatch) and, in `app.py`, that the dispatch asks for it and passes `started`, and with the real function on fake terminals on the real clock) · `models.py` against a fake `agy models` (the 300 s catalog, single flight, a caller that runs out of time, failures). With `PA_TEST_OMNIGENT_PYTHON` (a python that has Omnigent 0.23.0): the patched real package imports, and the same scenarios run on the real bridge module and in the namespace of the real `native_controls` (CI sets that variable from `tests/ci-real-environment.sh`; where `PA_TEST_REQUIRE_REAL` or `CI` asks for it, the layer fails instead of being skipped when it cannot run) |
| `tests/omnigent-apply-patches.sh` | the table and the contract of every row · the step with fake patches (order, arguments, failures, hangs, timeouts, `--strict`) · a running host (deferral, `--running-host ignore`, the step is not mistaken for a host, the `ps` branch) · the real patches through the step on a 0.23.0 tree, and on a 0.16.0 tree (the first start after an upgrade from 0.2.18: the two patches that know 0.16.0 apply, the other three say SKIPPING, nothing else is written, exit 0, with or without a host running) · the wiring (start script, hook, `install.sh`) |
| `tests/omnigent-agy-onboarding-patch.sh` | the onboarding patch, now also on 0.23.0 (its function text is the same as 0.16.0's); with an installed Omnigent 0.23.0, the patch applied to the real `bridge.py` |
| `tests/omnigent-agy-rpc-port-patch.sh`, `tests/omnigent_agy_rpc_port_behaviour_test.py` | the rpc-port patch: apply, idempotence, every guard, concurrent runs, and the patched logic against the original on a fake `/proc/net/tcp` and a fake clock; with a python that has psutil and httpx, and with an installed Omnigent, the same on the real library and the real package |
| `tests/omnigent-agy-instructions-patch.sh`, `tests/omnigent_agy_instructions_behaviour_test.py` | the instructions patch: apply, idempotence, every guard (a write that fails after each possible number of files, no space, symlinks), the functions it writes run directly, composition with the onboarding and model-switch patches; with a python that has Omnigent 0.23.0 and an installed one, the five patched files import and run next to the real package |
| `tests/omnigent-patch-composition.sh` | the five patches together on the complete 0.23.0 files: the fixtures and the patches' beliefs about `app.py` agree, all five through the step (pinned bytes, `.orig`, "already patched" with `--strict`), eight orders, the control that fails without the model-switch patch's second `app.py` state, and the CI workflow and this page name every patch of the table |
| `tests/test_omnigent_model_options_patch.py` | the Pi picker patch on 0.16.0 and 0.23.0: the fixtures are the wheels' own files, apply, idempotence, `--check` ("needs the patch" for a pristine file, "would be converged to the current edition" for one that an earlier edition left; both write nothing), the guards, the 0.23.0 picker as patched, and the wiring (the step lists the script first, with `has_check` true and not host-loaded); optional layers with the real 0.23.0 package and the real Pi |
| `tests/model-options-hook.sh`, `tests/native-maintenance-consumers.test.py` | the plugin hook runs the one step, and a step that fails or is missing does not stop the install |
