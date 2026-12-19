#!/usr/bin/env python3
"""Let the Omnigent web page list and switch the model of an Antigravity conversation.

What is missing upstream. Omnigent 0.23.0 starts an Antigravity conversation with the model chosen on
the page (`agy --model <id>`), but afterwards neither the host nor the conversation's runner can list
agy's models or change them: the host answers "model options are unsupported for harness
'antigravity-native'", and a model change from the page is not forwarded to agy. The page shows "No
usable models are available for this session" and the label stays at "Loading model...". The only way
to change the model is `/model` typed into agy's own terminal. Omnigent 0.26.0 does not have it either
(read in its package), and the page that ships in the 0.23.0 and 0.26.0 packages has no model menu for
Antigravity at all: a server that offers one carries its own page and its own server routes.

What this patch adds, on the host side only (the page and the server need their own change, see
docs/OMNIGENT-PATCHES.md):

  * `omnigent/harnesses/antigravity_native/models.py` (new): runs `agy models`, which prints one model
    per line as "<id><TAB><display name>". Each process keeps ONE catalog for 300 seconds. A conversation's
    runner answers the page's model-options request (the new route) and a model switch from the same
    one, so a switch does not run `agy models` again when the menu has just done it (the host's own answer
    is a frame handled in the host process, which has a catalog of its own). Callers that ask while a run
    is under way wait for that run (one run at a time), a caller that is short of time stops waiting with
    an error that says so while the run goes on and fills the cache, and a failure is never cached;
  * `omnigent/host/connect.py`: the host's model-options answer for `antigravity-native`;
  * `omnigent/runner/model_option_routes.py`: `GET /v1/sessions/{id}/antigravity-model-options` and
    the same list through the generic route;
  * `omnigent/runner/native_controls.py` and `omnigent/runner/app.py`: a `model_change` for an
    Antigravity conversation selects the model in agy. The runner answers within ONE deadline of 13
    seconds from the request (14 at the worst, with the one second of grace). The server waits 20 seconds
    for the page's request, and a conversation that was asleep takes about 4 seconds (5 to be safe) to wake
    before the runner sees the request, so 5 + 14 = 19 seconds is still inside the server's wait; with the
    14 seconds this used to have, a slow wake left no room. The catalog comes from the cache, or
    `agy models` runs with the time that is left less the 6 seconds the switch needs (7 seconds at most);
    the session's labels are waited for at most 2 seconds; the thread that types gets the deadline; and the
    answer does not wait for the server to be told the model (that goes on in the background, with the old
    fallback publish). Two requests of one conversation never type at once, also when one was given up
    while its thread still runs, and none starts while a message of Omnigent is being delivered to the
    terminal or waits for agy to turn idle (409), or while the runner is driving a turn of the conversation
    (409). That is looked at when the request comes and right before the thread starts, and then by the
    thread itself with the runner's own look (`idle_check`, which the handler gives it): right before it
    types, at every look at the list, right before every pair of keystrokes that makes agy read its list
    again, and right before Enter. What can still collide is only a message whose place in the runner's line
    is taken in the milliseconds between such a look and the keystroke it guards, and a person typing in the
    terminal or anything else that does not go through the runner's line.
    The runner's look reads only the runner's own tables of what it is doing: a turn that it drives, the
    messages that wait, the line in which messages are delivered. It does NOT read the table of the status
    that the terminal's reader reports ("running", "waiting", "idle"): the reader of a conversation that was
    woken replays the whole history when it starts and publishes a running and an idle edge for every turn
    that conversation ever had, a replayed edge looks like a live one, and a turn that ended in an error
    never publishes its idle edge, so that table can say "running" for an agy that sits idle at its prompt.
    A real agy refused the first pick on a conversation with history 11 times out of 12 for that reason.
    Whether agy is working is read from agy's own screen, by `inject_model_command` (its working marker is
    refused as busy before anything is typed), and a message that is being delivered is covered by the
    delivery line, the runner's turn slot or the waiting messages, which are set before the line is released
    and cleared only when the delivery is over.
    The labels of the session
    are read by the handler itself, so that a reading that failed (no answer, an error, a refusal, a body
    that is not the labels) is an answer of its own (503, nothing typed, at once) and not a guess at the
    terminal that spends the 5 seconds of the terminal wait; a session without labels is not an error. A
    switch that agy confirms after the request was answered or given up is still told to the server (once,
    when the thread ends). The answer to a refusal carries the reason, status and code that
    `inject_model_command` or the model list gives (busy, a message pending, still starting, text in the
    input box, the list did not show, the input box changed, not confirmed, another model applied, out of
    time) instead of one generic 503;
  * `omnigent/runner/native_controls.py` and `omnigent/runner/app.py`, a second change in the same two
    places: the runner reads a conversation's harness from the agent's spec, drops that spec when the first
    message of a conversation brings the agent's revision, and until it has read the spec again (a fraction
    of a second) the release's own dispatch of a `model_change` finds no harness and answers 204, with
    nothing typed, which the server takes as "applied" (a pick a tenth of a second after the first message of
    a new conversation was answered 200 and nothing was typed). `_antigravity_harness_for_model_change` (new)
    now waits for the harness, polling every 0.05 seconds for at most 3 seconds, but only while a turn of
    the conversation, a waiting message or a place in the delivery line shows that its first message is in
    flight; with nothing in flight the release's own answer stays. A harness that is still unknown after the
    3 seconds is answered 503 `session_not_ready`, with a sentence that says that nothing was applied (the
    server then puts the old model back and tells the page). The 13 seconds of the one deadline run from
    the moment the dispatch saw the request (the handler's `started` argument), so the wait is part of the
    deadline and not an addition to it. A 2xx is never given for a request in which nothing was asked of
    the terminal;
  * `omnigent/harnesses/antigravity_native/bridge.py`: `inject_model_command`, which types
    `/model <id>` into agy's terminal only when agy is idle and its input box is empty (nothing in it,
    or only one of agy's own mode hints, also when a narrow pane wraps the hint over rows). The box is
    found where agy draws it: the input row, which starts with ">", between the two lowest rule rows of
    the pane, directly above the list or the footer; the borders of a table or a code block that agy
    replays while it starts are rule-like rows too and are not taken for it. The function waits for
    agy's own model list to show the requested row as the highlighted row (or the only row of the whole
    list: every row under the input box is looked at, and a blank row between two rows is not trusted)
    before it presses Enter. A row is the requested model's row by its ID: its last field is exactly the
    requested id (a longer id that starts with it, or one that ends with it, is another row's id). The name
    in front of the id is not compared: agy's list and `agy models` do not always spell one model's name
    alike (a real agy 1.5.25 printed "Gemini 4 Hydrogen (High)" in its list while `agy models` said "Gemini
    Hydrogen (High)", and a row that was highlighted and right was refused for its name). Whatever agy draws
    under the input box is its list, so a row of the transcript that ends with the id is never taken for it.
    When the wait ends and a row of exactly this id is on the screen, the answer says what kept Enter from
    being pressed (the box did not read the command; the key hint of an open list is missing; another row
    is highlighted), and not that the list was not shown. After a wake agy's catalog is not loaded yet: the list for the command reads
    "No matches", and agy reads the list again only when a key arrives, however long it is waited for. So
    while the open list offers no row of the requested id, about every 0.8 seconds a pair of keystrokes
    (Backspace, then the id's last character) is sent that leaves the box as it was; the box is looked at
    again (it must read exactly the command, else the command is taken out and the answer is "the input
    box changed", 503, and Enter is not pressed), and then the list. The function accepts the change only
    when agy answers "Model set to <name>" or "Model already set to <name>" with the requested model's
    name (the catalog's, or the name that agy's list printed on the row that was highlighted before Enter),
    as soon as that row is on the screen, whole, and new since Enter (a row of an earlier switch never
    counts); a pick that is followed by a message keeps agy busy, and used to be answered only
    after the 5 seconds of the wait. If agy named another model it says which one is now active. The list
    and the answer have their own waits, and whatever it typed is taken out of the input box again on
    every failure. With text in the input box it refuses and leaves the text alone; only agy's working
    marker ("esc to cancel") means busy and is refused. A terminal that has just started and shows neither
    marker (a conversation that was asleep and is woken by the pick) is not busy: its idle footer ("? for
    shortcuts", with the composer drawn) is waited for, as long as the deadline leaves (at most 10
    seconds; 13 - 5.5 = 7.5 seconds from the runner's request), and when it does not come the answer is
    "still starting" with a code of its own, nothing typed. The runner is asked again (`idle_check`) right
    before the command is typed, at every look at the list, right before every pair of keystrokes and
    right before Enter: a message that is being delivered or a turn that has started is answered 409
    (`antigravity_native_message_pending`, `session_busy`) after the box was cleaned, and when what is in
    the box is no longer the command (Omnigent's own delivery has replaced it) the box is left alone.
    Given a deadline, every wait and every tmux call gets the smaller of its own limit
    and the time that is left, nothing is typed unless the list, agy's answer and the taking out still fit,
    Enter is not pressed unless the answer and the taking out still fit, and when the time is spent it stops
    and says how far the command got (nothing typed, typed and removed, or submitted and perhaps applied).

The code was written for Omnigent 0.23.0 on 2026-12-05 and corrected on 2026-12-17: agy hides its idle
footer while the input box holds text, so a draft used to be reported as "busy" (the draft is now looked
for first), and choosing the model that was already selected used to be reported as a failure although
agy had answered "Model already set to ..." (that answer now counts). The 0.23.0 code of 2026-12-05 was
tried with agy 1.5.25 on a 0.23.0 test server, through the server's own call for a model change
(PATCH /v1/sessions/<id> with model_override, not through a page that has the menu): switching, a model
that is not in the list, and the next message, which was delivered and recorded on the new model; the
two corrections of 2026-12-17 were tried the same way (the same model again, a draft in the input box).
On 2026-12-18 the function and the runner's handler were rewritten (the input box before the command, the
highlighted row, the model named in agy's answer, separate waits, taking out what was typed, the specific
reasons), and then again for the page's model pick (the one deadline, the shared catalog with its time to
live and single flight, the answer before the server is told the model, one change at a time per
conversation, models.py itself). That text was then run for real, once, the same day: real agy 1.5.25 in
real tmux, a host started the way the plugin starts it with this kit's five patches applied, and a local
copy of a 0.23.0 server's code (the stock 0.23.0 package with a layer of that server's own laid over it,
which offers the model menu and the routes for it) on the loopback interface, with the page's calls
replayed over HTTP (create a session, PATCH a model_override, send a message, read the stream: no real
browser, no Mac, no real server).
Agy's model list was recognised and picks were switched, and 12 of 13 cases passed (a pick on an idle
agy, the model that is already set, a pick while agy works (409, nothing typed), text in the box (409,
draft untouched), a model that is not in the catalog (400), two picks one millisecond apart (both 200,
serialised by the server), the model menu cold and warm). The 13th, a pick on a conversation that had
been woken a moment before, failed three times out of three: the runner called the terminal busy 0.1 to
0.25 seconds after it started, before agy had drawn its idle footer, and the same pick sent again was
accepted (200 in 0.7 s). The wait for the footer, the refusal while a message is being delivered, the
failed labels lookup, the mirroring of a late confirmed switch and the reading of every row under the box
are the changes made after that run. A second real run of the same day (the same arrangement) captured
the list for `/model <id>` verbatim (the list directly under the box with the highlighted row first, the
key hint, and a footer that holds only the model; after a wake the same list reads "No matches") and
showed the first pick on a sleeping conversation failing 5 times out of 5: the catalog was not loaded when
the list was drawn, and agy reads the list again only on a key (a longer wait alone did not help; one
extra pair of keystrokes, Backspace and the id's last character, 1.0 or 2.5 seconds after the empty list,
made the pick succeed in 2 of 2 tries by hand). The pair of keystrokes of this code, the acceptance of
agy's own answer as soon as it is seen, the way the box is found, the runner's look right before typing
and right before Enter, and the 13 seconds are the changes made after those runs. A third real run (the
text of those changes, the same arrangement, 2026-12-18 into 19) showed the pair of keystrokes working on
a real agy and found two faults, which this text corrects: the first pick on a conversation that was woken
and had a history was refused 11 times out of 12 (the runner's table of the terminal's status said
"running"; see "the runner's look" above), and a pick sent about a tenth of a second after the first
message of a new conversation was answered 200 with nothing typed (3 times: for a moment the runner could
not name the conversation's harness).
This text was run on a real agy again on 2026-12-19 (agy 1.5.25 in real tmux, a host started the way the
plugin starts it with this kit's five patches, a local copy of a 0.23.0 server's code with the routes of
the model menu on the loopback interface, the page's calls replayed over HTTP; no real browser, no Mac, no
real server). No turn could be answered on that test bed (agy answered each with an error), so the history
of a conversation was that of a turn that failed. The pick on a conversation with such a history passed on
the first try 6 times out of 6 (right after the failed turn; two wakes after `stop_session` that resumed
the conversation; one wake after `stop_session` that started afresh; two wakes after a restart of the
host that resumed it), where the text before it refused the pick right after a failed turn (503 after
0.14 s) and passed its 5 wake cases: the overlap of the reader's replay with the typing, which the third
run met, did not happen in this arrangement, so the replay itself is shown by fakes and the stale table by
the failed turn. A pick while agy ran a command of its own, which only agy's screen knows (agy's bash
mode, typed by hand), was refused 3 times out of 3 with nothing typed and was accepted once the command
had ended. 9 picks 50 to 150 ms after the first message of a new conversation were all refused honestly
(503 within 0.18 s, nothing typed, the old model on the server and in the terminal), 5 of them after the
runner had waited 0.05 to 0.06 s for the harness; the text before it answered 2 of 6 such picks with 200
and nothing typed. Not tried: a real browser, a Mac, a host installed by this kit, any other agy version,
a turn that really runs on a model, and the replay of a long history while the command is typed.
A fifth real run followed the same day (the same arrangement, turns still not answered; the text of the change
that makes the model's id the key of a row). 27 picks were all answered 200, with the command typed once and
Enter pressed once (7 of them needed the one pair of keystrokes of the empty list, as above): 17 with agy's
own names, 10 with the output of `agy models` made to spell the names otherwise by a wrapper of the test bed
(the ids, agy's own list and agy's answers were not touched). 22 of them were the first action on a
conversation that had a history, after `stop_session` or a restart of the host (4.0 to 5.2 s from the request,
the wake included), 16 on the Hydrogen models and 6 on the Helium ones; 5 were picks on an idle agy (0.6 s,
the first 2.2 s with the catalog cold). In the 17 picks with agy's own names its list and `agy models` both
spelled the models "Gemini Hydrogen (X)" and "Gemini Helium (X)" (the earlier captures had "Gemini 4
Hydrogen (X)"), and in all 27 agy's answer used the spelling of its list. The text of the round before, put
back as a control with the catalog spelled "Gemini 4 Hydrogen (X)" while agy's list said "Gemini Hydrogen
(X)", failed 3 picks out of 3 (503 after 8.6 to 12.6 s, five pairs of keystrokes each, nothing submitted).
See docs/OMNIGENT-PATCHES.md ("What was checked", "A fifth real run"). Nobody has read or reviewed this code;
it was written and checked by AI.

Guards:

  * a version gate -- only the Omnigent releases this was made for (EXPECTED_VERSIONS) are patched;
    anything else is reported and skipped. A later release that has the feature itself is skipped the
    same way, so nothing here has to be removed when upstream catches up;
  * four of the files are patched only when their SHA-256 is exactly that of the release's own file,
    and the result must have the recorded SHA-256. `bridge.py`, which the onboarding patch
    (omnigent-agy-onboarding-patch.py) changes too, gets the new function at one exact anchor instead,
    every name the function uses must exist in that file, and the result must parse; the two patches
    give the same bytes in either order. The function as an earlier kit inserted it (EARLIER_BRIDGE_FUNCTIONS,
    by SHA-256) is replaced in its place, so that a host an earlier kit patched gets this one instead of a
    refusal at every start (a new kit does not install Omnigent again); any other text of the function is
    refused. `runner/app.py`, which omnigent-agy-instructions-patch.py changes
    too, is also accepted in the state that patch leaves it in (and then gets this patch's change, with the
    result that either order gives), and the file with both changes counts as already patched (ALSO_GATED);
  * all or nothing: every file is checked before the first one is written, and a file that is neither
    the release's own nor this patch's result stops the whole patch. The files are written in an order
    in which every intermediate state imports: models.py, bridge.py, native_controls.py,
    model_option_routes.py, connect.py, app.py;
  * the pristine file is kept as `<name>.orig` on the first run. It is created exclusively and from the
    very bytes that were checked; a name that is already there as a file is kept as it is, and one that
    is a symlink (dangling or not) makes the patch refuse rather than write through it;
  * every file goes to a uniquely named temporary file in the same directory (mode copied), is flushed
    and synced, and is renamed over the old one, so neither a reader nor a concurrent run sees a partial
    file and a hard link into the package cache is never written through;
  * a scoped install (PI_AGENT_HOME) never patches an Omnigent outside it. --site-packages names a
    directory directly and bypasses that guard (tests and build time only).

A running Omnigent host keeps the code it loaded, and its runner zygote fingerprints every `*.py` of the
package when it starts: changing these files under a running host makes the zygote refuse its next fork
(docs/OPERATIONS-GOTCHAS.md section 24), and the host itself gets none of this until it is restarted. So
this runs before a host starts: omnigent-apply-patches.py runs it at every Pi Web start and right after
the plugin installed Omnigent, and by default skips it while a host of the install is running.

It never fails the service: every abnormal path logs and exits 0 (use --strict to fail a build).
"""

from __future__ import annotations

import argparse
import ast
import builtins
import glob
import hashlib
import os
import re
import stat
import symtable
import sys
import tempfile

# The releases this was made for. Adding one means porting the patch to it: new SHA-256 values for the
# four gated files, a new diff for each, and the anchor of bridge.py read again (docs/OMNIGENT-PATCHES.md).
EXPECTED_VERSIONS = ["0.23.0"]

ANTIGRAVITY = os.path.join("omnigent", "harnesses", "antigravity_native")
MODELS_PATH = os.path.join(ANTIGRAVITY, "models.py")
BRIDGE_PATH = os.path.join(ANTIGRAVITY, "bridge.py")
BRIDGE_ANCHOR = "\n\n\ndef send_interaction_keys_via_tui("
BRIDGE_FUNCTION = "inject_model_command"
# The function as earlier kits inserted it, by the SHA-256 of its text. Omnigent is not installed again when only the
# kit changes (the plugin replaces its Omnigent for another version or a damaged copy, not for a new kit), so a host that
# an earlier kit patched still has that text in bridge.py; without this table the patch would refuse such a file ("already
# has a different inject_model_command") at every start, and the host would keep the earlier function. With it, exactly
# that text is replaced by BRIDGE_FUNCTION_SOURCE in its place, which gives the bytes a fresh patch gives; any other text
# is still refused. A kit that changes BRIDGE_FUNCTION_SOURCE adds the text it replaces here, and its test fixture
# (tests/fixtures/omnigent-0.23.0-agy-model-switch.kit-<kit>.inject_model_command.py.txt).
EARLIER_BRIDGE_FUNCTIONS = {
    "2e1bdd848bd758ccd04e1f58e73abba18cf8e3657d5e2432410275f468c65e98": "kit 0.2.19",
}

# Roots to search when --tool-dir is not given: the uv tool install and the native installer's bundled copy.
DEFAULT_ROOTS = (
    os.path.expanduser("~/.local/share/uv/tools/omnigent"),
    os.path.expanduser("~/.local/share/pi-agent/data/omnigent-plugin/uv/tools/omnigent"),
)

MODELS_SHA256 = '50b86826bcee1db7ee4e3636f5a10f03287d840d94bbe600adb73ceb02aa1082'

MODELS_SOURCE = r'''"""Authenticated model discovery from the official Antigravity CLI."""

from __future__ import annotations

import re
import subprocess
import threading
import time

from omnigent.harnesses.antigravity_native.launch import agy_binary_path

_MODEL_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]*")
_ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
# One catalog for the whole process: the page's model menu and a model switch read the same one, so
# a switch does not run `agy models` again when the menu has just done it. An account's list changes
# rarely, and a cold run of `agy models` is the slowest step of a switch.
_MODEL_OPTIONS_TTL_S = 300.0
# What one run of `agy models` may take. It runs in a thread of its own: a caller that has less time
# than this stops waiting and the run goes on, so its result is there for the next try.
_MODEL_LIST_TIMEOUT_S = 12.0
# How long past that a run is still waited for before it counts as lost and the next caller starts one.
_MODEL_LIST_GRACE_S = 5.0
_model_options_cache: dict[str, tuple[float, list[dict[str, object]]]] = {}
_model_options_flights: dict[str, _Flight] = {}
# Guards the two dicts above and nothing else; it is never held while agy runs.
_model_options_lock = threading.Lock()


class _Flight:
    """One run of `agy models`, shared by every caller that asks for the catalog while it runs."""

    def __init__(self) -> None:
        self.done = threading.Event()
        self.rows: list[dict[str, object]] | None = None
        self.failure: tuple[str, str, str] | None = None
        self.started = time.monotonic()


def _failure(reason: str, code: str, message: str) -> RuntimeError:
    error = RuntimeError(message)
    # The runner's handler for a model change answers with these (the same convention as
    # inject_model_command in bridge.py); the routes that list the models ignore them.
    error.agy_model_switch = {"reason": reason, "status": 503, "code": code, "person": False}
    return error


def _copy(rows: list[dict[str, object]]) -> list[dict[str, object]]:
    return [dict(row) for row in rows]


def _read_catalog(executable: str) -> list[dict[str, object]]:
    try:
        result = subprocess.run(
            [executable, "models"],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=_MODEL_LIST_TIMEOUT_S,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        raise _failure(
            "list_timeout",
            "antigravity_native_model_list_timeout",
            f"'agy models' did not answer within {_MODEL_LIST_TIMEOUT_S:g} s.",
        ) from exc
    except (OSError, subprocess.SubprocessError) as exc:
        raise _failure(
            "list_failed",
            "antigravity_native_model_list_failed",
            "Could not run 'agy models'; check the Antigravity CLI login.",
        ) from exc
    if result.returncode:
        raise _failure(
            "list_failed",
            "antigravity_native_model_list_failed",
            f"'agy models' failed with code {result.returncode}; check the Antigravity CLI login.",
        )
    options: dict[str, dict[str, object]] = {}
    for line in _ANSI_ESCAPE.sub("", result.stdout).splitlines():
        model_id, separator, display_name = line.partition("\t")
        model_id, display_name = model_id.strip(), display_name.strip()
        if not separator or not _MODEL_ID.fullmatch(model_id) or not display_name:
            continue
        if any(ord(char) < 32 or ord(char) == 127 for char in display_name):
            continue
        options.setdefault(
            model_id,
            {
                "id": model_id,
                "model": model_id,
                "displayName": display_name,
                "isDefault": False,
            },
        )
    if not options:
        raise _failure(
            "list_failed",
            "antigravity_native_model_list_failed",
            "'agy models' returned no usable model choices.",
        )
    return list(options.values())


def _finish(
    executable: str,
    flight: _Flight,
    stamp: float,
    rows: list[dict[str, object]] | None,
    failure: tuple[str, str, str] | None,
) -> None:
    with _model_options_lock:
        if rows is not None:
            _model_options_cache[executable] = (stamp, rows)
        if _model_options_flights.get(executable) is flight:
            del _model_options_flights[executable]
    flight.rows, flight.failure = rows, failure
    flight.done.set()


def _run_flight(executable: str, flight: _Flight, now: float | None) -> None:
    rows: list[dict[str, object]] | None = None
    failure: tuple[str, str, str] | None = None
    try:
        rows = _read_catalog(executable)
    except RuntimeError as exc:
        info = getattr(exc, "agy_model_switch", None) or {}
        failure = (
            str(info.get("reason", "list_failed")),
            str(info.get("code", "antigravity_native_model_list_failed")),
            str(exc),
        )
    except Exception:
        failure = (
            "list_failed",
            "antigravity_native_model_list_failed",
            "Could not read the answer of 'agy models'; check the Antigravity CLI login.",
        )
    _finish(executable, flight, time.monotonic() if now is None else now, rows, failure)


def cached_antigravity_cli_model_options(
    *, now: float | None = None
) -> list[dict[str, object]] | None:
    """Return the catalog when a fresh one is already known, else None.

    It never runs agy and never waits, so a caller that is short of time can look first.
    """
    executable = agy_binary_path()
    timestamp = time.monotonic() if now is None else now
    with _model_options_lock:
        cached = _model_options_cache.get(executable)
        if cached is not None and timestamp - cached[0] < _MODEL_OPTIONS_TTL_S:
            return _copy(cached[1])
    return None


def list_antigravity_cli_model_options(
    *, now: float | None = None, budget_s: float | None = None
) -> list[dict[str, object]]:
    """Return agy's authenticated tab-separated catalog, caching successful runs.

    One catalog and one run per process: a fresh catalog is returned without running agy,
    and a caller that arrives while `agy models` runs waits for that run instead of starting
    another. budget_s is how long this caller may wait (None: until the run is over, which
    it is within _MODEL_LIST_TIMEOUT_S). A caller that runs out of budget gets an error that
    says so, and the run goes on in its thread and fills the cache for the next try. A failed
    run is never cached.

    The CLI does not report a default, so every row remains an explicit pick.
    Errors never become an empty or fabricated catalog; each carries an agy_model_switch
    attribute (reason, status, code) that the runner's handler for a model change answers with.
    """
    executable = agy_binary_path()
    timestamp = time.monotonic() if now is None else now
    with _model_options_lock:
        cached = _model_options_cache.get(executable)
        if cached is not None and timestamp - cached[0] < _MODEL_OPTIONS_TTL_S:
            return _copy(cached[1])
        flight = _model_options_flights.get(executable)
        if flight is not None and time.monotonic() - flight.started > _MODEL_LIST_TIMEOUT_S + _MODEL_LIST_GRACE_S:
            flight = None  # a run that ought to be long over is not waited for again
        leader = flight is None
        if leader:
            flight = _Flight()
            _model_options_flights[executable] = flight
    if leader:
        try:
            threading.Thread(
                target=_run_flight, args=(executable, flight, now), name="agy-models", daemon=True
            ).start()
        except RuntimeError:
            _finish(
                executable,
                flight,
                timestamp,
                None,
                (
                    "list_failed",
                    "antigravity_native_model_list_failed",
                    "Could not start 'agy models' (no thread was available).",
                ),
            )
    wait_s = _MODEL_LIST_TIMEOUT_S + _MODEL_LIST_GRACE_S if budget_s is None else max(0.0, budget_s)
    if not flight.done.wait(wait_s):
        if budget_s is None:
            message = "'agy models' did not answer; check the Antigravity CLI login."
        else:
            message = (
                f"'agy models' did not answer within {round(wait_s, 1):g} s; it is still running, "
                "so try again in a moment."
            )
        raise _failure("list_timeout", "antigravity_native_model_list_timeout", message)
    if flight.failure is not None:
        raise _failure(*flight.failure)
    return _copy(flight.rows or [])
'''

BRIDGE_FUNCTION_SOURCE = r'''def inject_model_command(
    bridge_dir: Path,
    *,
    model: str,
    display_name: str,
    timeout_s: float = 5.0,
    confirm_timeout_s: float = 5.0,
    ready_timeout_s: float = 10.0,
    deadline: float | None = None,
    idle_check: "Callable[[], str | None] | None" = None,
) -> None:
    """Select an authenticated catalog model and require agy's confirmation.

    The command is typed only into an idle agy whose input box is empty (nothing in it,
    or only one of agy's own mode hints, wrapped over several rows or not), and Enter is
    pressed only when agy's list shows the requested model as the highlighted row or as
    the only row of the whole list, so a startup notice cannot consume the slash and
    another row cannot be picked. A row is the requested model's row by its ID: its last
    field is exactly the requested id (another id that starts or ends with it is another
    last field). The name in front of the id is not compared: agy's list and `agy models`
    do not always spell one model's name alike, and the id is the stable key. Success needs
    agy's own answer, "Model set to <name>" or "Model already set to <name>", to name the
    requested model: by the catalog's display name or by the name that agy's list printed
    on the highlighted row (agy answers in the spelling of its own list). The answer counts
    as soon as it is on the screen and new since Enter: one that was on the screen before
    Enter (the answer of an earlier switch) never counts, and one that names another
    model is waited out (agy idle, or the end of the wait) before it is reported.

    The input box is looked for between the two lowest rule rows of the screen, where its
    row starts with ">" (the rows that _agy_input_region reads). Rule-like rows elsewhere,
    such as the border of a table or of a code block in the transcript that agy replays
    while it starts, are not the box.

    A terminal that has just started (a conversation that was asleep) shows no input box
    for a moment, and then a box without agy's idle footer. That is "still starting", not
    "busy": it is waited for, and when it does not come in time the call refuses with its
    own reason ("starting") and nothing typed. Busy is only what agy's working marker
    ("esc to cancel") says, and text in the input box is refused at once.

    Such a terminal has a second problem. agy 1.5.25 loads its model catalog a while after
    it has drawn its prompt, and a list that it draws for "/model <id>" before that reads
    "No matches" and stays so: agy reads its list again only when a key arrives, and
    waiting longer does not change it (real agy, 2026-12-18: one more pair of keystrokes
    made the same pick succeed). So while the list is open and offers no row for the model,
    about every 0.8 seconds (the last one at least 0.3 seconds before the wait ends) a pair of
    keystrokes is sent, Backspace and then the last character of the id: the text of the box
    is the same afterwards, and agy reads its list again. After each pair the box has to read
    exactly the command again (agy has 0.6 seconds to draw it); anything else is taken out of
    the box and refused ("input_changed"), unless the runner says that a message is being
    delivered, which is then the reason. Enter is pressed under the same rule as before: for
    the highlighted row, or the only row.

    The waits are separate: up to timeout_s to find the terminal, up to ready_timeout_s
    for agy's prompt, up to timeout_s from the typing for the list (the refreshes are
    inside it), up to confirm_timeout_s from Enter for the answer, and about two and a
    half seconds to take the typed text out again.

    deadline is the time.monotonic() instant by which the whole call, the taking out
    included, has to be over (None: no limit besides the waits above). Every wait and
    every tmux call then gets the smaller of its own limit and the time that is left
    (the tmux calls run here with that limit and not through the helpers of this module,
    which each allow ten seconds). The wait for the prompt ends while the list, agy's
    answer and the taking out still fit: typing is not started unless they do, Enter is
    not pressed unless the answer and the taking out still fit, and when the time is
    spent the call stops with a refusal that says how far the command got.

    idle_check is the runner's own look at its conversation: a function without arguments
    that returns None while the terminal is free to type into, "message" while a message
    is being delivered to the terminal or waits for the running turn to end, and any other
    true value (the runner gives "turn") while a turn is active. It is called right before
    the command is typed, at every look at the list while the command is in the box, right
    before each pair of keystrokes and right before Enter. When it says the terminal is not
    free nothing more is typed: before the command, the call refuses with 409 and the
    terminal is left alone; after it, Enter is not pressed and the command is taken out of
    the box, unless the box does not read the command any more (the delivery of the message
    has taken the box over), which is then left alone, because it is not ours. An exception
    of the function is not swallowed. A message that takes its place in the milliseconds
    between a call and the keystroke it guards is not seen.

    Failures that tell the person something are RuntimeErrors whose agy_model_switch
    attribute holds the reason, the HTTP status and the error code the runner answers
    with; whatever was typed is taken out of the input box on every failure before Enter,
    and after Enter when the command is still in the box.
    """
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/-]*", model):
        raise ValueError("Antigravity requires a model id from its catalog.")
    if not display_name or any(ord(char) < 32 or ord(char) == 127 for char in display_name):
        raise ValueError("Antigravity requires a valid model display name.")

    end = float("inf") if deadline is None else deadline
    # What the deadline keeps back for what has to follow: taking typed text out again, the
    # shortest wait for agy's answer that pressing Enter is worth, the shortest wait for the
    # list that typing is worth.
    cleanup_s, answer_floor_s, list_floor_s = 2.5, 2.0, 1.0
    work_end = end - cleanup_s  # the calls before the taking out stop here
    # While the list is open and has no row of the model: how often agy is made to read it again
    # (the first time that long after the typing), how long before the end of the wait for the list
    # the last time can be (agy draws the list again in a few milliseconds), and how long agy has to
    # draw the box as the command again after a pair of keystrokes before that is taken for a
    # changed box.
    refresh_s, refresh_floor_s, settle_s = 0.8, 0.3, 0.6

    class Late(Exception):
        """No time is left for a tmux call, or it did not answer in the time it had."""

    def failure(reason, status, code, message, person=False):
        error = RuntimeError(message)
        error.agy_model_switch = {"reason": reason, "status": status, "code": code, "person": person}
        return error

    def seconds(value):
        return f"{round(max(0.0, value), 1):g}"

    def too_little():
        return failure(
            "timeout", 503, "antigravity_native_model_timeout",
            f"Only {seconds(end - time.monotonic())} s were left for the model change, too little to "
            "do it safely, so nothing was typed into the terminal. Try again.",
        )

    def exited():
        return failure(
            "terminal_exited", 503, "antigravity_native_terminal_exited",
            "The Antigravity terminal exited; restart the session.",
        )

    def squash(text):
        return "".join(text.split())

    # What agy 1.5.25 draws in an empty input box, one line for each of its modes (strings of
    # the agy binary; Default mode draws nothing), and the shape they all have, for a mode a
    # later agy adds. A narrow pane wraps them, so they are compared without whitespace.
    hints = {
        squash(text)
        for text in (
            "Plan mode: research & plan only (shift+tab to cycle)",
            "Accept-edits mode: file edits auto-approved (shift+tab to cycle)",
            "Auto mode: edits & safe commands auto-approved (shift+tab to cycle)",
            "Best-of-N mode: parallel arms, /model to pick models (shift+tab to cycle)",
        )
    }
    hint_head = re.compile(r"[A-Za-z][A-Za-z0-9-]{0,30} mode:")
    hint_shape = re.compile(r"[A-Za-z][A-Za-z0-9-]{0,30}mode:[^()]{1,120}\(shift\+tabtocycle\)")
    command = f"/model {model}"
    wanted = squash(command)

    def box(pane_text):
        # What the input box holds, without whitespace, so a command that agy wrapped over
        # rows reads like the one-row command.
        return squash("".join(_agy_draft_candidate_lines(_agy_input_region(pane_text))))

    def box_is_empty(pane_text):
        rows = _agy_draft_candidate_lines(_agy_input_region(pane_text))
        text = squash("".join(rows))
        # A hint of a mode that agy adds later has the shape of the known ones, and its first
        # row starts with the one-word mode name ("please Plan mode: ..." is somebody's text).
        return not text or text in hints or (
            hint_head.match(rows[0]) is not None and hint_shape.fullmatch(text) is not None
        )

    def chrome(text):
        return (
            not text
            or _agy_separator_line(text)
            or "enter Select" in text
            or _AGY_IDLE_MARKER in text
            or _AGY_ACTIVE_MARKER in text
        )

    def is_requested_row(text):
        # A row of agy's list reads "<name>  <id>" (the highlighted one starts with "> "). It is the
        # requested row when its LAST FIELD is exactly the requested id: the id is the stable key. The name
        # in front of it is not compared, because agy's list and `agy models` do not always spell one model's
        # name alike ("Gemini 4 Hydrogen (High)" in the list, "Gemini Hydrogen (High)" from `agy models`; a
        # real agy 1.5.25, 2026-12-19), and a row that was rejected for its name, highlighted and correct,
        # ended the pick as "not shown". Bounded by the field: another id that starts with the requested one
        # ("m-high-fast" for "m-high"), or ends with it ("x-m-high"), is another last field. Something has to
        # stand in front of the id (the name): a line that holds only the id is the end of a row that a narrow
        # pane wrapped, not a row. The box row ("> /model <id>") is not a row of the list.
        body = text.lstrip(">").strip()
        fields = body.split()
        return not body.startswith("/") and len(fields) > 1 and fields[-1] == model

    def row_name(text):
        # What the row calls the model: the row without its last field, the id (the name agy's own list prints).
        return " ".join(text.lstrip(">").split()[:-1])

    def mounted(pane_text):
        # agy has drawn its input box: between the two lowest rule rows of the screen there is its
        # input row (it starts with ">", or it is a paste placeholder), the row that _agy_input_region
        # reads. Right after a start the screen is empty, or has the header, or replays a transcript
        # whose tables and code blocks have rule-like borders; what _agy_input_region reads then
        # (the last two rules, the last eight rows) is not the box, so the box is not judged before
        # it is there (or before the idle footer, which is drawn last). Known limit: a replayed block
        # whose own lowest two rules enclose a row that starts with ">" is taken for the box.
        lines = pane_text.splitlines()
        rules = [index for index, line in enumerate(lines) if _agy_separator_line(line)]
        return len(rules) >= 2 and any(
            line.strip().startswith(">") or _AGY_PASTE_PLACEHOLDER_RE.search(line)
            for line in lines[rules[-2] + 1 : rules[-1]]
        )

    def box_bottom(lines):
        # The index of the rule under the input box: the section that _agy_input_region reads (the
        # lowest one that holds the prompt). None while agy has not drawn the box.
        rules = [index for index, line in enumerate(lines) if _agy_separator_line(line)]
        if len(rules) < 2:
            return None
        for index in range(len(rules) - 2, -1, -1):
            if any(
                line.strip().startswith(">") or _AGY_PASTE_PLACEHOLDER_RE.search(line)
                for line in lines[rules[index] + 1 : rules[index + 1]]
            ):
                return rules[index + 1]
        return rules[-1]

    def list_rows(pane_text):
        # The rows of agy's list: agy draws it under the input box, so they are every row between the
        # box's lower rule and the key hint (or the footer), and nothing else counts. How far they can be
        # taken for ALL of its rows:
        #   "whole"  one block of rows;
        #   "split"  a blank row sits between two of the rows: a layout that nobody has seen, so nothing
        #            is concluded from the rows (not "only", not "highlighted");
        #   "none"   nothing is drawn under the box, or there is no box: agy's list is not open, whatever
        #            else the screen shows.
        # Whatever agy draws under the box IS its list, whether or not the requested id is in it ("No
        # matches" before the catalog is loaded, other models), and a row of the id anywhere else on the
        # screen is never taken for a row of it. Kit 0.2.19 looked for the requested row elsewhere too when
        # nothing was under the box, for a list drawn above the box (a layout no real agy has shown); a
        # message of the person in the transcript that starts with ">" and ends with the id was then taken
        # for the highlighted row, and Enter was pressed with no list open (finding R6-1 of its review).
        # The key hint is read the same way: list_open below.
        lines = [line.strip() for line in pane_text.splitlines()]
        bottom = box_bottom(lines)
        if bottom is None:
            return [], "none"
        area = []
        for text in lines[bottom + 1 :]:
            if text and chrome(text):
                break
            area.append(text)
        filled = [index for index, text in enumerate(area) if text]
        if not filled:
            return [], "none"
        whole = all(area[index] for index in range(filled[0], filled[-1] + 1))
        return [area[index] for index in filled], "whole" if whole else "split"

    def list_open(pane_text):
        # agy's list is open: its key hint ("enter Select") is under the input box, where agy draws the
        # list. The same words anywhere else on the screen are not an open list: in kit 0.2.19 a key hint
        # in the transcript counted as one, and with nothing under the box it let Enter be pressed (R6-1),
        # sent pairs of keystrokes for a list that was not there, and made the cleanup press Escape and
        # say that the box could not be cleared when it was empty.
        lines = [line.strip() for line in pane_text.splitlines()]
        bottom = box_bottom(lines)
        return bottom is not None and "enter Select" in "\n".join(lines[bottom + 1 :])

    def picker(pane_text):
        # (the command is in the box, agy lists a row of the requested id, that row is the highlighted
        # one or the only one of the whole list, agy offers Enter, and the name that row carries)
        rows, shape = list_rows(pane_text)
        mine = [text for text in rows if is_requested_row(text)]
        marked = [text for text in rows if text.startswith(">")]
        selected = len(mine) == 1 and shape == "whole" and (
            (len(marked) == 1 and marked[0] == mine[0]) or len(rows) == 1
        )
        return (
            box(pane_text) == wanted, bool(mine), selected, list_open(pane_text),
            row_name(mine[0]) if selected else "",
        )

    def answers(pane_text):
        # Every "Model set to <name>" / "Model already set to <name>" row of the screen, with
        # the row after it (a long name wraps in a narrow pane).
        lines = pane_text.splitlines()
        found = []
        for index, line in enumerate(lines):
            match = re.match(r"^\s*(?:⎿\s*)?Model (?:already )?set to (.+?)\s*$", line)
            if match:
                found.append((match.group(1), lines[index + 1].strip() if index + 1 < len(lines) else ""))
        return found

    # The names that agy's answer ("Model set to <name>") may carry for the requested model: the catalog's
    # (`agy models`) and, once the highlighted row is seen, the one agy's list prints for it. Both come
    # from agy and may be spelled differently ("Gemini 4 Hydrogen (High)", "Gemini Hydrogen (High)"); a
    # real agy answered in the spelling of its own list.
    answer_names = {squash(display_name)}

    def names_requested(answer):
        return any(
            text == want or text.startswith(want + ":")
            for want in answer_names
            for text in (squash(answer[0]), squash(answer[0] + answer[1]))
        )

    def sanitized(name):
        name = " ".join(re.sub(r"[^\w .()+&,:/-]", "", name).split())[:80]
        return name or "another model"

    def settled(pane_text):
        return _AGY_IDLE_MARKER in pane_text and box_is_empty(pane_text) and not list_open(pane_text)

    def nap(wait_end):
        time.sleep(min(_TMUX_POLL_INTERVAL_S, max(0.0, wait_end - time.monotonic())))

    try:
        info = _wait_for_tmux_info(bridge_dir, timeout_s=max(0.0, min(timeout_s, end - time.monotonic())))
    except RuntimeError as exc:
        raise failure("terminal_unavailable", 503, "antigravity_native_terminal_unavailable", str(exc)) from exc
    socket_path, target = info["socket_path"], info["tmux_target"]

    def tmux(args, until):
        # One tmux call, with the limit every call of this module has (_TMUX_SEND_TIMEOUT_S) or
        # the time up to `until` when that is shorter. Late when there is no time for it or it
        # does not answer in time.
        limit = min(_TMUX_SEND_TIMEOUT_S, until - time.monotonic())
        if limit <= 0:
            raise Late()
        try:
            return subprocess.run(
                ["tmux", "-S", socket_path, *args],
                check=False,
                capture_output=True,
                text=True,
                timeout=limit,
            )
        except subprocess.TimeoutExpired as exc:
            raise Late() from exc

    def run_tmux(*args, until):
        # Like the module's _run_tmux: a RuntimeError when tmux cannot be run or fails.
        try:
            proc = tmux(args, until)
        except OSError as exc:
            raise RuntimeError(f"tmux could not be executed: {exc}") from exc
        if proc.returncode != 0:
            detail = proc.stderr.strip() or proc.stdout.strip() or "<no output>"
            raise RuntimeError(f"tmux command failed (rc={proc.returncode}): {detail}")

    def capture(until, strict=False):
        # Like the module's _capture_pane: the pane text, "" on any failure, and "" when there
        # is no time left (strict: Late then).
        try:
            proc = tmux(("capture-pane", "-p", "-t", target), until)
        except Late:
            if strict:
                raise
            return ""
        except OSError:
            return ""
        return proc.stdout if proc.returncode == 0 else ""

    def alive(until):
        # Like the module's _session_alive, except that a call that does not answer in time is
        # Late and not "gone".
        try:
            return tmux(("has-session", "-t", target), until).returncode == 0
        except OSError:
            return False

    def remove_typed():
        # Home and kill-to-end, the keys Omnigent's own delivery clears a leftover draft with;
        # then look. A list that is still open gets one Escape, and there is a second go. True
        # when the input box is back to empty (nothing, or agy's own hint) and no list is open.
        # It never runs past the deadline: False then.
        try:
            for attempt in (0, 1):
                for key in ("C-a", "C-k"):
                    run_tmux("send-keys", "-t", target, key, until=end)
                limit = min(time.monotonic() + (1.5 if attempt == 0 else 1.0), end)
                while True:
                    now = capture(end)
                    if now.strip() and box_is_empty(now) and not list_open(now):
                        return True
                    if time.monotonic() >= limit:
                        break
                    nap(limit)
                if attempt == 0 and list_open(now):
                    # Escape closes the list; it is not sent otherwise, because it cancels a running turn.
                    run_tmux("send-keys", "-t", target, "Escape", until=end)
        except (RuntimeError, Late):
            pass
        return False

    def give_up(reason, status, code, message, *, clear=True):
        if clear and not remove_typed():
            message += (
                " The text that was typed could not be removed from the input box; clear it in the terminal."
            )
        return failure(reason, status, code, message)

    def not_free(kind, typed, left_alone=False):
        # The refusal for what idle_check said: (reason, status, code, message).
        if kind == "message":
            reason, code = "message_pending", "antigravity_native_message_pending"
            text = (
                "A message for this conversation is being delivered to Antigravity or is waiting for it "
                "to turn idle. Change the model once it has been delivered"
            )
        else:
            reason, code = "busy", "session_busy"
            text = "Wait until Antigravity is idle before changing its model"
        if not typed:
            text += "; nothing was typed into the terminal." if kind == "message" else "."
        else:
            text += ": Enter was not pressed and no command was submitted."
            if left_alone:
                text += " The input box no longer held the command, so it was left alone."
        return reason, 409, code, text

    def check_free(*, typed):
        # Ask the runner (idle_check) whether the terminal is still free, and refuse when it is not.
        # With the command in the box it is taken out first, unless the box does not read the command
        # any more: a message that is being delivered has taken the box over, and what is in it is not ours.
        kind = None if idle_check is None else idle_check()
        if not kind:
            return
        if not typed:
            raise failure(*not_free(kind, False))
        look = capture(end)
        if look.strip() and box(look) != wanted:
            raise failure(*not_free(kind, True, left_alone=True))
        raise give_up(*not_free(kind, True))

    # How far the command got: "start" nothing typed, "typed" the command is in the input box,
    # "entering" Enter is being sent (it may or may not have arrived), "entered" Enter was sent.
    stage = "start"
    try:
        if not alive(end):
            raise exited()
        pane = capture(end, strict=True)
        # Idle is agy's idle footer with an empty input box above it. Right after a start agy has
        # drawn neither (then the box, but not yet the footer): that is not busy. It is waited
        # for, in steps, with the time that the list, agy's answer and the taking out leave
        # (ready_timeout_s at most); only agy's working marker means busy.
        waited_from = time.monotonic()
        ready_end = min(waited_from + ready_timeout_s, end - (list_floor_s + answer_floor_s + cleanup_s))
        while True:
            if _AGY_ACTIVE_MARKER in pane:
                raise failure("busy", 409, "session_busy", "Wait until Antigravity is idle before changing its model.")
            if mounted(pane) or _AGY_IDLE_MARKER in pane:
                # agy hides its idle footer while the input box holds text, so look at the box
                # before judging idleness: otherwise a draft is reported as "busy".
                if not box_is_empty(pane):
                    raise failure(
                        "input_not_empty", 409, "antigravity_native_input_not_empty",
                        "Clear the text in the Antigravity terminal's input box before changing its model.",
                        person=True,
                    )
                if _AGY_IDLE_MARKER in pane:
                    break
            if time.monotonic() >= ready_end:
                if ready_end <= waited_from:
                    raise too_little()  # no time to wait at all
                raise failure(
                    "starting", 503, "antigravity_native_not_ready",
                    f"Antigravity is still starting: its prompt was not ready after {seconds(time.monotonic() - waited_from)} s, "
                    "so nothing was typed into the terminal. Try again in a moment.",
                )
            nap(ready_end)
            if not alive(end):
                raise exited()
            pane = capture(end, strict=True)
        if end - time.monotonic() < list_floor_s + answer_floor_s + cleanup_s:
            raise too_little()
        check_free(typed=False)

        stage = "typed"
        run_tmux("send-keys", "-t", target, "-l", command, until=work_end)
        started = time.monotonic()
        wait_end = min(started + timeout_s, work_end - answer_floor_s)
        tried = started  # when agy was last made to read its list again (before that: when the command was typed)
        while True:
            check_free(typed=True)
            pane = capture(work_end)
            in_box, listed, selected, offered, listed_name = picker(pane)
            if in_box and listed and selected and offered:
                # The row of the id is the highlighted (or the only) one: whatever name agy's list gives it,
                # agy's answer may use that spelling as well as the catalog's.
                if listed_name:
                    answer_names.add(squash(listed_name))
                break
            now = time.monotonic()
            if in_box and offered and not listed and now - tried >= refresh_s and wait_end - now >= refresh_floor_s:
                # agy's list is open and has no row of this model: its catalog may not be loaded yet,
                # and agy reads its list again only when a key arrives. Backspace and the last character
                # of the id leave the box as it is. The box has to read the command again, or it is not
                # ours any more.
                check_free(typed=True)
                run_tmux("send-keys", "-t", target, "BSpace", until=work_end)
                run_tmux("send-keys", "-t", target, "-l", model[-1], until=work_end)
                tried = time.monotonic()
                settle_end = min(tried + settle_s, work_end)
                while True:
                    pane = capture(work_end)
                    if box(pane) == wanted:
                        break
                    if time.monotonic() >= settle_end:
                        # A delivery that has taken the box over is not a box that went wrong.
                        check_free(typed=True)
                        raise give_up(
                            "input_changed", 503, "antigravity_native_input_changed",
                            "The input box of Antigravity did not read the command after agy was made to read its "
                            "list again, so Enter was not pressed and no command was submitted. Try again.",
                        )
                    nap(settle_end)
                continue
            if time.monotonic() >= wait_end:
                if listed:
                    # A row of exactly this id is on the screen, so it is not "not shown": say what kept
                    # Enter from being pressed.
                    if not in_box:
                        raise give_up(
                            "input_changed", 503, "antigravity_native_input_changed",
                            f"Antigravity's list shows a row for {model}, but the input box did not read the command, "
                            "so Enter was not pressed and no command was submitted. Try again.",
                        )
                    if not offered:
                        raise give_up(
                            "list_not_open", 503, "antigravity_native_list_not_open",
                            f"Antigravity shows a row for {model}, but not the key hint 'enter Select' of an open list, "
                            "so Enter was not pressed and no command was submitted.",
                        )
                    raise give_up(
                        "row_not_selected", 503, "antigravity_native_model_not_selected",
                        f"Antigravity's list did not highlight {display_name} within {seconds(wait_end - started)} s, "
                        "so Enter was not pressed and no command was submitted.",
                    )
                raise give_up(
                    "picker_not_shown", 503, "antigravity_native_picker_not_shown",
                    f"Antigravity did not show the requested model choice within {seconds(wait_end - started)} s; "
                    "no command was submitted.",
                )
            nap(wait_end)
        before = [name for name, _ in answers(pane)]
        if end - time.monotonic() < answer_floor_s + cleanup_s:
            raise give_up(
                "timeout", 503, "antigravity_native_model_timeout",
                "Not enough time was left to wait for Antigravity's answer, so Enter was not pressed "
                "and no command was submitted.",
            )
        check_free(typed=True)
        stage = "entering"
        run_tmux("send-keys", "-t", target, "Enter", until=work_end)
        stage = "entered"
        started = time.monotonic()
        wait_end = min(started + confirm_timeout_s, work_end)
        while True:
            pane = capture(work_end)
            now = answers(pane)
            # agy's older rows scroll off the top: what is new is what follows the longest tail of
            # the rows seen before Enter that is also the head of the rows now.
            names = [name for name, _ in now]
            keep = next(
                n for n in range(min(len(before), len(now)), -1, -1) if before[len(before) - n :] == names[:n]
            )
            fresh = now[keep:]
            if fresh and names_requested(fresh[-1]):
                # The last new answer names the requested model: agy's own word, new since Enter, so it
                # does not wait for agy to turn idle (a message that was sent right after the pick keeps
                # agy busy for as long as its turn runs).
                return
            if fresh and (settled(pane) or time.monotonic() >= wait_end):
                # The last new answer decides, and it names another model.
                active = sanitized(fresh[-1][0])
                raise failure(
                    "wrong_model", 503, "antigravity_native_wrong_model",
                    f"Antigravity applied {active} instead of {display_name}; the terminal is now "
                    f"using {active}, not the model it had before.",
                )
            if time.monotonic() >= wait_end:
                break
            nap(wait_end)
        if box(pane) == wanted:
            raise give_up(
                "enter_lost", 503, "antigravity_native_model_unconfirmed",
                "Antigravity did not take the command; it was removed from the input box. Try again.",
            )
        raise failure(
            "not_confirmed", 503, "antigravity_native_model_unconfirmed",
            f"Antigravity did not confirm the switch to {display_name} within {seconds(wait_end - started)} s. "
            "The command was submitted, so it may still apply; check the model shown in the terminal "
            "before trying again.",
        )
    except Late:
        # The time ran out inside a tmux call. Say how far the command got.
        if stage == "start":
            raise failure(
                "timeout", 503, "antigravity_native_model_timeout",
                "The Antigravity terminal did not answer in time, so nothing was typed into it. Try again.",
            ) from None
        if stage == "typed":
            raise give_up(
                "timeout", 503, "antigravity_native_model_timeout",
                "The Antigravity terminal did not answer in time; Enter was not pressed and no command "
                "was submitted.",
            ) from None
        # Enter was being sent: it may or may not have arrived, so the command may still apply.
        raise give_up(
            "timeout", 503, "antigravity_native_model_timeout",
            "The Antigravity terminal did not answer in time after Enter. The command may have been "
            "submitted, so it may still apply; check the model shown in the terminal before trying again.",
        ) from None
    except Exception as exc:
        if getattr(exc, "agy_model_switch", None) is None and stage in ("typed", "entering"):
            remove_typed()
        raise
'''

# (path inside site-packages, SHA-256 of the release's own file, SHA-256 after the patch, unified diff),
# in the order they are written. A diff line that is empty stands for an empty context line.
GATED = (
    # the runner's handler for a model change of an Antigravity conversation
    (os.path.join('omnigent', 'runner', 'native_controls.py'),
     '3c103ab5861bf4ea27589920f163431e774415ad8ad835b00674d3f2c85a7428',
     '474d7c26c048efa5d1bc4633f4ceff2e4d6241d5a9c075e0a5e897c766c71f16',
     r'''--- a/omnigent/runner/native_controls.py
+++ b/omnigent/runner/native_controls.py
@@ -90,6 +90,42 @@
 _CLAUDE_CONTROL_BUDGET_S = 18.0


+# A model change of an Antigravity conversation has one deadline, from the request to the answer.
+# The server waits about 20 s for the answer, counted from the person's pick, and then rolls the pick
+# back. A conversation that is asleep is woken first: that takes about 4 s (allow 5) before this handler
+# sees the request, and the tunnel the request comes through does not enforce the server's wait. So the
+# runner keeps to its own 13 s (14 s at the very worst, with the grace below): 5 + 14 = 19 s, which is
+# inside the server's 20 s. Module-level so tests can tighten the budget.
+_ANTIGRAVITY_MODEL_CHANGE_BUDGET_S = 13.0
+
+
+# What the switch itself needs once the model list is known (inject_model_command refuses to start
+# with less than 5.5 s); the list is waited for only while this much of the budget remains.
+_ANTIGRAVITY_MODEL_CHANGE_SWITCH_S = 6.0
+
+
+# The longest the labels of the session are waited for.
+_ANTIGRAVITY_LABELS_WAIT_S = 2.0
+
+
+# How far past the deadline a thread that types into the terminal is waited for before the person
+# is answered without it.
+_ANTIGRAVITY_MODEL_CHANGE_GRACE_S = 1.0
+
+
+# A session whose agent is being synced (its first message was just taken in) has no harness the
+# runner can name until the spec is read again. A model change that comes in that moment waits for it
+# at most this long, and is answered 503 (not applied) when it is still unknown.
+_ANTIGRAVITY_HARNESS_WAIT_S = 3.0
+
+# How often the harness is looked at again during that wait.
+_ANTIGRAVITY_HARNESS_POLL_S = 0.05
+
+
+# Conversations whose terminal a model change is typing into right now.
+_antigravity_model_changes: set[str] = set()
+
+
 class _ClaudeControlDeadline(threading.Event):
     """A ``cancellable_injection`` flag that sets itself once the control's budget is spent.

@@ -303,6 +339,10 @@
     """Native-harness control handlers the runner app's event dispatch calls."""

     codex_native_model_options: Callable[[str], Coroutine[Any, Any, list[_JsonObject]]]
+    antigravity_harness_for_model_change: Callable[
+        [str], Coroutine[Any, Any, tuple[str | None, Response | None]]
+    ]
+    handle_antigravity_native_model_change: Callable[..., Coroutine[Any, Any, Response]]
     handle_claude_native_btw_dismiss: Callable[[str], Coroutine[Any, Any, Response]]
     handle_claude_native_clear: Callable[[str], Coroutine[Any, Any, Response]]
     handle_claude_native_compact: Callable[[str], Coroutine[Any, Any, Response]]
@@ -1753,6 +1793,352 @@
             )
         return Response(status_code=204)

+    async def _record_antigravity_native_model(conv_id: str, model_id: str) -> None:
+        """Tell the server which model agy now runs, once the person has been answered."""
+        try:
+            response = await server_client.post(
+                f"/v1/sessions/{urllib.parse.quote(conv_id, safe='')}/events",
+                json={"type": "external_model_change", "data": {"model": model_id}},
+                timeout=5.0,
+            )
+            response.raise_for_status()
+        except Exception:
+            # The confirmed CLI change cannot be rolled back by a failed mirror.
+            # Its reader persists the same model when the next turn begins.
+            _logger.warning("Could not persist confirmed Antigravity model for %s", conv_id)
+            _publish_event(
+                conv_id,
+                {"type": "session.model", "conversation_id": conv_id, "model": model_id},
+            )
+
+    async def _antigravity_harness_for_model_change(
+        conv_id: str,
+    ) -> tuple[str | None, Response | None]:
+        """The harness of a session whose model is to change, or the refusal to give instead.
+
+        The runner reads a session's harness from the agent's spec, and drops that spec when the
+        first message of a conversation brings the agent's revision; until the spec is read again
+        it cannot name the harness, and a model change that came in that moment was answered 204 --
+        "applied" -- with the terminal never asked. While a message or a turn of the session is in
+        flight the harness is waited for, at most ``_ANTIGRAVITY_HARNESS_WAIT_S``, and the caller
+        goes on with it; a harness that is still unknown after that is a 503, which the server
+        takes as "not applied" (it puts the old model back and tells the page). With nothing in
+        flight the answer is the release's own: no harness, nothing to ask (None, None)."""
+        harness = _session_harness_name(conv_id)
+        if harness is not None:
+            return harness, None
+        if (
+            conv_id not in _active_turns
+            and not _session_message_buffers.get(conv_id)
+            and _ingest_next_seq.get(conv_id, 0) <= _ingest_now_serving.get(conv_id, 0)
+        ):
+            return None, None
+        waited_since = time.monotonic()
+        give_up_at = waited_since + _ANTIGRAVITY_HARNESS_WAIT_S
+        while time.monotonic() < give_up_at:
+            await asyncio.sleep(_ANTIGRAVITY_HARNESS_POLL_S)
+            harness = _session_harness_name(conv_id)
+            if harness is not None:
+                _logger.info(
+                    "model change for session=%s: waited %.2f s for the session's harness "
+                    "(its agent was being set up), then went on",
+                    conv_id,
+                    time.monotonic() - waited_since,
+                )
+                return harness, None
+        _logger.warning(
+            "model change for session=%s: the session's harness is still unknown after %.1f s "
+            "(its agent is being set up); nothing was asked of the terminal",
+            conv_id,
+            _ANTIGRAVITY_HARNESS_WAIT_S,
+        )
+        return None, JSONResponse(
+            status_code=503,
+            content={
+                "error": "session_not_ready",
+                "detail": (
+                    "The conversation's agent is still being set up (its first message was just "
+                    "sent), so the terminal was not asked to change its model and nothing was "
+                    "applied. Try again in a moment."
+                ),
+            },
+        )
+
+    async def _handle_antigravity_native_model_change(
+        conv_id: str,
+        model: str | None,
+        started: float | None = None,
+    ) -> Response:
+        from omnigent.harnesses.antigravity_native.bridge import (
+            ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY,
+            bridge_dir_for_bridge_id,
+            inject_model_command,
+        )
+        from omnigent.harnesses.antigravity_native.models import (
+            cached_antigravity_cli_model_options,
+            list_antigravity_cli_model_options,
+        )
+
+        def _not_free() -> str | None:
+            """Why the terminal is not free to type into, as far as the runner itself knows: "turn"
+            (the runner is driving a turn of this conversation), "message" (a message is being
+            delivered to the terminal, or waits for the running turn to end), or None. Only reads of
+            the runner's tables, so the thread that types can ask too (inject_model_command's
+            idle_check): it sees the same state, at the moment it asks.
+
+            What is NOT asked is the table of the terminal's status (``_native_pane_status``): the
+            reader of a conversation that was woken replays the whole history on its first read and
+            publishes a running and an idle edge for every turn it ever had, and a replayed edge looks
+            like a live one -- a pick on a conversation with history was refused for as long as the
+            replay lasted (1 of 12 passed on a real agy). Whether agy is working right now is read
+            from its screen by inject_model_command itself (the working marker is refused as busy
+            before anything is typed)."""
+            if conv_id in _active_turns:
+                return "turn"
+            # A message that Omnigent is delivering to the terminal (taken in, not yet a turn) or
+            # that waits for the running turn to end is pasted into the same input box, so the
+            # typed command must not meet it.
+            if _session_message_buffers.get(conv_id) or _ingest_next_seq.get(
+                conv_id, 0
+            ) > _ingest_now_serving.get(conv_id, 0):
+                return "message"
+            return None
+
+        def _not_idle() -> Response | None:
+            """The refusal to give while the terminal is not free to type into; None when it is."""
+            why = _not_free()
+            if why == "turn":
+                return JSONResponse(
+                    status_code=409,
+                    content={"error": "session_busy", "detail": "Wait until Antigravity is idle."},
+                )
+            if why == "message":
+                return JSONResponse(
+                    status_code=409,
+                    content={
+                        "error": "antigravity_native_message_pending",
+                        "detail": (
+                            "A message for this conversation is being delivered to Antigravity "
+                            "or is waiting for it to turn idle. Change the model once it has "
+                            "been delivered; nothing was typed into the terminal."
+                        ),
+                    },
+                )
+            return None
+
+        async def _session_labels() -> dict[str, str] | None:
+            """The labels of the session; None when the server did not give them (a session
+            without labels gives an empty mapping)."""
+            try:
+                response = await server_client.get(
+                    f"/v1/sessions/{urllib.parse.quote(conv_id, safe='')}/labels",
+                    timeout=1.0,
+                )
+            except (httpx.HTTPError, DatabricksAuthError):
+                return None
+            if response.status_code != 200:
+                return None
+            try:
+                body = response.json()
+            except ValueError:
+                return None
+            if not isinstance(body, dict):
+                return None
+            labels = body.get("labels")
+            if labels is None:
+                return {}
+            if not isinstance(labels, dict):
+                return None
+            return {str(key): str(value) for key, value in labels.items()}
+
+        # One deadline from the request to the answer: every wait below gets what is left of it,
+        # and inject_model_command stops by it. ``started`` is when the runner took the request in
+        # (the dispatch may have waited for the session's harness first); never later than now.
+        began = time.monotonic() if started is None else min(started, time.monotonic())
+        deadline = began + _ANTIGRAVITY_MODEL_CHANGE_BUDGET_S
+        if not model or not model.strip():
+            return JSONResponse(
+                status_code=400,
+                content={
+                    "error": "invalid_input",
+                    "detail": "Choose an Antigravity model explicitly.",
+                },
+            )
+        refusal = _not_idle()
+        if refusal is not None:
+            return refusal
+        try:
+            # A catalog that is already known costs nothing (the page's model menu has just read
+            # it). Otherwise `agy models` runs with the time that is left less what the switch
+            # itself needs; a run that is not over by then goes on in its thread and fills the
+            # cache for the next try.
+            options = cached_antigravity_cli_model_options()
+            if options is None:
+                options = await asyncio.to_thread(
+                    list_antigravity_cli_model_options,
+                    budget_s=deadline - time.monotonic() - _ANTIGRAVITY_MODEL_CHANGE_SWITCH_S,
+                )
+            selected = next((option for option in options if option["id"] == model.strip()), None)
+            if selected is None:
+                return JSONResponse(
+                    status_code=400,
+                    content={
+                        "error": "invalid_input",
+                        "detail": "Model is not in Antigravity's catalog.",
+                    },
+                )
+            # Labels the server did not give are not the same as labels it does not have: the
+            # terminal of a conversation is found by its bridge id, and a guess would send the
+            # request to look for a terminal that is not there for the whole of the wait.
+            try:
+                labels = await asyncio.wait_for(
+                    _session_labels(),
+                    timeout=max(0.1, min(_ANTIGRAVITY_LABELS_WAIT_S, deadline - time.monotonic())),
+                )
+            except asyncio.TimeoutError:
+                labels = None
+            if labels is None:
+                _logger.warning(
+                    "antigravity-native model change for session=%s: the labels of the session "
+                    "were not read",
+                    conv_id,
+                )
+                return JSONResponse(
+                    status_code=503,
+                    content={
+                        "error": "antigravity_native_model_timeout",
+                        "detail": (
+                            "The server did not answer in time (or refused) when asked for the "
+                            "labels of the session, so nothing was typed into the terminal. "
+                            "Try again."
+                        ),
+                    },
+                )
+            bridge_dir = bridge_dir_for_bridge_id(
+                labels.get(ANTIGRAVITY_NATIVE_BRIDGE_ID_LABEL_KEY) or conv_id
+            )
+            if conv_id in _antigravity_model_changes:
+                return JSONResponse(
+                    status_code=409,
+                    content={
+                        "error": "antigravity_native_model_change_in_progress",
+                        "detail": (
+                            "Another model change of this conversation is still running in its "
+                            "terminal; wait until it is over."
+                        ),
+                    },
+                )
+            # Looked at again, with nothing awaited between here and the start of the thread: a
+            # message or a turn may have come in while the list and the labels were waited for.
+            refusal = _not_idle()
+            if refusal is not None:
+                return refusal
+            # Held until the thread that types is over, also when this request is given up
+            # (cancelled, or answered because the time is spent) while it still runs.
+            _antigravity_model_changes.add(conv_id)
+            given_up = False
+            mirrored = False
+
+            def _mirror_once() -> None:
+                # The person is answered first and the server learns the model afterwards, so a
+                # slow or lost mirror cannot delay or fail a switch that agy has confirmed.
+                nonlocal mirrored
+                if mirrored:
+                    return
+                mirrored = True
+                mirror = asyncio.create_task(
+                    _record_antigravity_native_model(conv_id, str(selected["id"])),
+                    name=f"antigravity-model-mirror-{conv_id}",
+                )
+                _background_tasks.add(mirror)
+                mirror.add_done_callback(_background_tasks.discard)
+
+            def _injection_ended(finished: asyncio.Future[None]) -> None:
+                _antigravity_model_changes.discard(conv_id)
+                if finished.cancelled() or finished.exception() is not None:
+                    return  # (the exception is read here, so one nobody waits for is not left unread)
+                if given_up:
+                    # agy confirmed the switch after the person was answered without it (or the
+                    # request went away): the server still has to be told the model.
+                    _mirror_once()
+
+            injection = asyncio.ensure_future(
+                asyncio.to_thread(
+                    inject_model_command,
+                    bridge_dir,
+                    model=str(selected["id"]),
+                    display_name=str(selected["displayName"]),
+                    timeout_s=5.0,
+                    confirm_timeout_s=5.0,
+                    deadline=deadline,
+                    idle_check=_not_free,
+                )
+            )
+            injection.add_done_callback(_injection_ended)
+            # inject_model_command stops by the deadline itself; the extra second is for a call
+            # that does not return. wait() leaves the thread alone when it gives up.
+            try:
+                finished, _ = await asyncio.wait(
+                    {injection},
+                    timeout=max(0.0, deadline - time.monotonic())
+                    + _ANTIGRAVITY_MODEL_CHANGE_GRACE_S,
+                )
+            except asyncio.CancelledError:
+                given_up = True
+                if injection.done() and not injection.cancelled() and injection.exception() is None:
+                    _mirror_once()  # it was over before the cancellation came
+                raise
+            if not finished:
+                given_up = True
+                return JSONResponse(
+                    status_code=503,
+                    content={
+                        "error": "antigravity_native_model_timeout",
+                        "detail": (
+                            "Antigravity's terminal did not finish the model change in time. The "
+                            "command may still be applied; check the model shown in the terminal "
+                            "before trying again."
+                        ),
+                    },
+                )
+            injection.result()
+        except (RuntimeError, ValueError, OSError, httpx.HTTPError) as exc:
+            # inject_model_command says why it did not switch (busy, still starting, text in the
+            # input box, the list did not show the model, not confirmed, another model applied,
+            # out of time) and with which status, and the model list says why it has none; any
+            # other error stays the generic answer that hides the raw text.
+            why = getattr(exc, "agy_model_switch", None)
+            if (
+                isinstance(why, dict)
+                and why.get("status") in (409, 503)
+                and isinstance(why.get("code"), str)
+            ):
+                _logger.warning(
+                    "antigravity-native model change for session=%s did not switch (%s): %s",
+                    conv_id,
+                    why.get("reason"),
+                    exc,
+                )
+                return JSONResponse(
+                    status_code=why["status"],
+                    content={
+                        "error": why["code"],
+                        "detail": str(exc),
+                        **({"waiting_on_person": True} if why.get("person") is True else {}),
+                    },
+                )
+            return JSONResponse(
+                status_code=503,
+                content={
+                    "error": "antigravity_native_model_failed",
+                    "detail": _client_safe_error_detail(
+                        exc, context="antigravity-native model change"
+                    ),
+                },
+            )
+        _mirror_once()
+        return Response(status_code=204)
+
     async def _handle_kiro_native_model_change(
         conv_id: str,
         model: str | None,
@@ -2640,6 +3026,8 @@
         return Response(status_code=204)

     return NativeControls(
+        antigravity_harness_for_model_change=_antigravity_harness_for_model_change,
+        handle_antigravity_native_model_change=_handle_antigravity_native_model_change,
         codex_native_model_options=_codex_native_model_options,
         handle_claude_native_btw_dismiss=_handle_claude_native_btw_dismiss,
         handle_claude_native_clear=_handle_claude_native_clear,
'''),
    # the runner's model list for an Antigravity conversation
    (os.path.join('omnigent', 'runner', 'model_option_routes.py'),
     '20e81f8b15ac1f8113320f26d0caa167cb81d94d35444eb3f31875c652712180',
     '64ae1d5dc49a8c6e18596227ad46a6082d43aea7ed412719338210aab6a9a972',
     r'''--- a/omnigent/runner/model_option_routes.py
+++ b/omnigent/runner/model_option_routes.py
@@ -202,6 +202,34 @@
             )
         return JSONResponse(status_code=200, content={"models": models})

+    @app.get("/v1/sessions/{session_id}/antigravity-model-options")
+    async def get_session_antigravity_model_options(session_id: str) -> JSONResponse:
+        if _session_harness_name(session_id) != "antigravity-native":
+            return JSONResponse(status_code=200, content={"models": []})
+        from omnigent.harnesses.antigravity_native.models import (
+            list_antigravity_cli_model_options,
+        )
+
+        try:
+            models = await asyncio.to_thread(list_antigravity_cli_model_options)
+        except Exception as exc:
+            _logger.warning(
+                "Antigravity-native model discovery failed for session=%s",
+                session_id,
+                exc_info=True,
+                extra={"session_id": session_id},
+            )
+            return JSONResponse(
+                status_code=503,
+                content={
+                    "error": "antigravity_native_model_options_failed",
+                    "detail": _client_safe_error_detail(
+                        exc, context="antigravity-native model options"
+                    ),
+                },
+            )
+        return JSONResponse(status_code=200, content={"models": models})
+
     @app.get("/v1/sessions/{session_id}/cursor-model-options")
     async def get_session_cursor_model_options(session_id: str) -> JSONResponse:
         if _session_harness_name(session_id) != "cursor-native":
@@ -383,6 +411,8 @@
             return await get_session_kiro_model_options(session_id)
         if harness == "devin-native":
             return await get_session_devin_model_options(session_id)
+        if harness == "antigravity-native":
+            return await get_session_antigravity_model_options(session_id)
         return JSONResponse(status_code=200, content={"models": []})

     @app.post("/v1/sessions/{session_id}/skills/resolve")
'''),
    # the host's model-options answer for antigravity-native
    (os.path.join('omnigent', 'host', 'connect.py'),
     'ddb95f53389f934a0da8864e726336fe4dbf305c32c16cc6f15e548b7b64e6e5',
     'cb6a36cca9f8e65aa25486cfb15945c43dde4c3608b7d1eb02555ec1bb1b6e2c',
     r'''--- a/omnigent/host/connect.py
+++ b/omnigent/host/connect.py
@@ -4416,6 +4416,21 @@
                 models=with_source(pi_models),
             )

+        if harness == "antigravity-native":
+            from omnigent.harnesses.antigravity_native.models import (
+                list_antigravity_cli_model_options,
+            )
+
+            try:
+                models = await asyncio.to_thread(list_antigravity_cli_model_options)
+            except (RuntimeError, ValueError, OSError) as exc:
+                return HostModelOptionsResultFrame(
+                    request_id=frame.request_id, status="failed", error=str(exc)
+                )
+            return HostModelOptionsResultFrame(
+                request_id=frame.request_id, status="ok", models=with_source(models)
+            )
+
         if harness == "devin-native":
             # devin authenticates through its own CLI login; the host shells
             # ``devin models list`` (list_devin_cli_model_options) to preview the
'''),
    # the runner's model_change dispatch
    (os.path.join('omnigent', 'runner', 'app.py'),
     '17ee2990872e90ddcab355899018aacc20a0a23b7cf85d6382638ac9d9148871',
     '4691e67fc7f54be559b5bb5bc5c6fb731034010fd8fe9b53bb237ef33fb6ac49',
     r'''--- a/omnigent/runner/app.py
+++ b/omnigent/runner/app.py
@@ -8483,7 +8483,15 @@

         if body_type == "model_change":
             harness = _session_harness_name(conversation_id)
+            _model_change_began = time.monotonic()
+            if harness is None:
+                harness, _harness_refusal = await _antigravity_harness_for_model_change(
+                    conversation_id
+                )
+                if _harness_refusal is not None:
+                    return _harness_refusal
             if harness in (
+                "antigravity-native",
                 "claude-native",
                 "codex-native",
                 "cursor-native",
@@ -8524,6 +8532,12 @@
                         conversation_id,
                         model,
                     )
+                if harness == "antigravity-native":
+                    return await _handle_antigravity_native_model_change(
+                        conversation_id,
+                        model,
+                        started=_model_change_began,
+                    )
                 if harness == "opencode-native":
                     return await _handle_opencode_native_model_change(
                         conversation_id,
@@ -8984,6 +8998,12 @@
         server_client=server_client,
     )
     _codex_native_model_options = _native_controls.codex_native_model_options
+    _antigravity_harness_for_model_change = (
+        _native_controls.antigravity_harness_for_model_change
+    )
+    _handle_antigravity_native_model_change = (
+        _native_controls.handle_antigravity_native_model_change
+    )
     _handle_claude_native_btw_dismiss = _native_controls.handle_claude_native_btw_dismiss
     _handle_claude_native_clear = _native_controls.handle_claude_native_clear
     _handle_claude_native_compact = _native_controls.handle_claude_native_compact
'''),
)


# More states of a file of the table above, for a file that another kit patch changes too:
# omnigent-agy-instructions-patch.py also changes runner/app.py (it has to know the app.py this patch leaves, and this
# patch has to know the app.py that one leaves, or it reports the file as unknown at every start after both ran). The
# columns are those of GATED; a row is tried when the file is not in the state of the GATED row of the same path.
#   c0cce42f...  what the instructions patch makes of the release's own app.py (this patch has not run yet)
#   c1ae1039...  the same file with this patch's change as well: the result of either order, and "already patched" here
# The diff is the one of GATED, with the line numbers of the c0cce42f... text
# (tests/fixtures/omnigent-0.23.0/app.py.model-switch.after-instructions.diff is the same bytes; a test compares them).
ALSO_GATED = (
    (os.path.join('omnigent', 'runner', 'app.py'),
     'c0cce42f5c1af54f787818c6892d63c7c186086ce846507da798cd798bcfadc9',
     'c1ae1039ae368640de13bc8f949c0bdce4a7a32530d43dacb08691d63fbc1690',
     r'''--- a/omnigent/runner/app.py
+++ b/omnigent/runner/app.py
@@ -8497,7 +8497,15 @@

         if body_type == "model_change":
             harness = _session_harness_name(conversation_id)
+            _model_change_began = time.monotonic()
+            if harness is None:
+                harness, _harness_refusal = await _antigravity_harness_for_model_change(
+                    conversation_id
+                )
+                if _harness_refusal is not None:
+                    return _harness_refusal
             if harness in (
+                "antigravity-native",
                 "claude-native",
                 "codex-native",
                 "cursor-native",
@@ -8538,6 +8546,12 @@
                         conversation_id,
                         model,
                     )
+                if harness == "antigravity-native":
+                    return await _handle_antigravity_native_model_change(
+                        conversation_id,
+                        model,
+                        started=_model_change_began,
+                    )
                 if harness == "opencode-native":
                     return await _handle_opencode_native_model_change(
                         conversation_id,
@@ -8998,6 +9012,12 @@
         server_client=server_client,
     )
     _codex_native_model_options = _native_controls.codex_native_model_options
+    _antigravity_harness_for_model_change = (
+        _native_controls.antigravity_harness_for_model_change
+    )
+    _handle_antigravity_native_model_change = (
+        _native_controls.handle_antigravity_native_model_change
+    )
     _handle_claude_native_btw_dismiss = _native_controls.handle_claude_native_btw_dismiss
     _handle_claude_native_clear = _native_controls.handle_claude_native_clear
     _handle_claude_native_compact = _native_controls.handle_claude_native_compact
'''),
)


class Refused(Exception):
    """The patch cannot be applied safely; nothing more is written."""


def log(msg: str) -> None:
    print(f"[omnigent-agy-model-switch-patch] {msg}", flush=True)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def find_site_packages(root: str) -> str | None:
    """Return omnigent's site-packages, whichever CPython built the env."""
    hits = sorted(glob.glob(os.path.join(root, "lib", "python3.*", "site-packages")))
    return hits[-1] if hits else None


def installed_versions(site_packages: str) -> list[str]:
    found = []
    for path in sorted(glob.glob(os.path.join(site_packages, "omnigent-*.dist-info"))):
        name = os.path.basename(path)
        found.append(name[len("omnigent-") : -len(".dist-info")])
    return found


_HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


def apply_diff(source: str, diff: str) -> str:
    """Apply a unified diff strictly: every context and removed line must be where the diff says."""
    lines = source.splitlines(keepends=True)
    out: list[str] = []
    cursor = 0
    body = diff.splitlines(keepends=True)
    index = 0
    while index < len(body) and not body[index].startswith("@@"):
        index += 1
    while index < len(body):
        match = _HUNK.match(body[index])
        if not match:
            raise Refused(f"unexpected diff line {body[index]!r}")
        start = int(match.group(1)) - (0 if match.group(2) == "0" else 1)
        if start < cursor:
            raise Refused("overlapping hunks")
        out.extend(lines[cursor:start])
        cursor = start
        index += 1
        while index < len(body) and not body[index].startswith("@@"):
            line = body[index]
            if line.startswith("\\"):
                index += 1
                continue
            tag, text = (line[:1], line[1:]) if line.strip("\r\n") else (" ", "\n")
            if tag in (" ", "-"):
                if cursor >= len(lines) or lines[cursor] != text:
                    raise Refused(f"diff context does not match at line {cursor + 1}")
                if tag == " ":
                    out.append(text)
                cursor += 1
            elif tag == "+":
                out.append(text)
            else:
                raise Refused(f"unexpected diff line {line!r}")
            index += 1
    out.extend(lines[cursor:])
    return "".join(out)


def function_source(source: str, name: str) -> str | None:
    """The text of the one top-level function `name`; None when there is none, "<duplicate>" for several."""
    tree = ast.parse(source)
    found = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == name]
    if len(found) != 1:
        return None if not found else "<duplicate>"
    lines = source.splitlines(keepends=True)
    return "".join(lines[found[0].lineno - 1 : found[0].end_lineno])


def module_names(tree: ast.Module) -> set[str]:
    """Every name the module itself defines at its top level, also inside module-level if/try/with blocks."""
    names: set[str] = set()
    stack: list[ast.AST] = list(tree.body)
    while stack:
        node = stack.pop()
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            names.add(node.name)
        elif isinstance(node, (ast.Import, ast.ImportFrom)):
            names.update((a.asname or a.name).split(".")[0] for a in node.names)
        elif isinstance(node, (ast.Assign, ast.AnnAssign, ast.AugAssign, ast.For, ast.AsyncFor)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            for target in targets:
                names.update(n.id for n in ast.walk(target) if isinstance(n, ast.Name))
            stack.extend(getattr(node, "body", []) + getattr(node, "orelse", []))
        else:
            for field in ("body", "orelse", "finalbody", "handlers"):
                value = getattr(node, field, None)
                if isinstance(value, list):
                    stack.extend(value)
    return names


def global_names_used(function_text: str) -> set[str]:
    """The names a function (and the functions inside it) looks up outside itself."""
    used: set[str] = set()

    def walk(table: symtable.SymbolTable) -> None:
        for symbol in table.get_symbols():
            if symbol.is_global() and symbol.is_referenced():
                used.add(symbol.get_name())
        for child in table.get_children():
            walk(child)

    walk(symtable.symtable(function_text, "<inject_model_command>", "exec"))
    return used


def read(path: str) -> tuple[bytes, os.stat_result]:
    info = os.lstat(path)
    if not stat.S_ISREG(info.st_mode):
        raise Refused(f"{path} is not a regular file")
    with open(path, "rb") as handle:
        return handle.read(), info


def fsync_directory(directory: str) -> None:
    """Make the rename durable where the platform lets a directory be synced; never an error."""
    try:
        fd = os.open(directory, os.O_RDONLY)
    except OSError:
        return
    try:
        os.fsync(fd)
    except OSError:
        pass
    finally:
        os.close(fd)


def keep_pristine(backup: str, raw: bytes, info: os.stat_result) -> bool:
    """Create ``backup`` from the bytes that were checked, unless it is already there.

    Returns True when it was created. The create is exclusive (O_EXCL), so there is no check-then-copy
    window, and it never follows a name somebody planted: a symlink at ``backup``, dangling or not,
    makes the patch refuse. A partial copy is removed again.
    """
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(backup, flags, 0o600)
    except FileExistsError:
        try:
            plain = stat.S_ISREG(os.lstat(backup).st_mode)
        except OSError:
            plain = True  # gone again in the meantime: somebody else made it, which is all we wanted
        if not plain:
            raise Refused(f"{backup} is there but is not a regular file -- refusing to patch without a real backup")
        return False
    done = False
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(raw)
            handle.flush()
            os.fchmod(handle.fileno(), stat.S_IMODE(info.st_mode))
            try:
                os.fsync(handle.fileno())
            except OSError:
                pass
        os.utime(backup, ns=(info.st_atime_ns, info.st_mtime_ns))
        done = True
    finally:
        if not done:
            try:
                os.unlink(backup)
            except OSError:
                pass
    return True


def write_atomically(target: str, data: bytes, mode: int) -> None:
    """Replace ``target`` with ``data`` through a uniquely named file in the same directory."""
    directory = os.path.dirname(target)
    fd, temporary = tempfile.mkstemp(prefix="." + os.path.basename(target) + ".",
                                     suffix=".patch-tmp", dir=directory)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fchmod(handle.fileno(), mode)
            try:
                os.fsync(handle.fileno())
            except OSError:
                pass
        os.replace(temporary, target)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise
    fsync_directory(directory)


def plan(site_packages: str) -> list[tuple[str, bytes | None, bytes, int]]:
    """Return (target, pristine bytes or None for a new file, new bytes, mode) for every file to write.

    Raises Refused when any file is not what this patch knows; nothing has been written by then.
    """
    writes: list[tuple[str, bytes | None, bytes, int]] = []

    bridge = os.path.join(site_packages, BRIDGE_PATH)
    raw, info = read(bridge)
    models = os.path.join(site_packages, MODELS_PATH)
    try:
        models_raw, _ = read(models)
    except FileNotFoundError:
        writes.append((models, None, MODELS_SOURCE.encode("utf-8"), stat.S_IMODE(info.st_mode)))
    else:
        if sha256(models_raw) != MODELS_SHA256:
            raise Refused(f"{MODELS_PATH} exists and is not this patch's file")

    text = raw.decode("utf-8")
    present = function_source(text, BRIDGE_FUNCTION)
    earlier = None
    if present is not None and present != BRIDGE_FUNCTION_SOURCE:
        earlier = EARLIER_BRIDGE_FUNCTIONS.get(sha256(present.encode("utf-8")))
    if present is None or earlier:
        if present is None and text.count(BRIDGE_ANCHOR) != 1:
            raise Refused(f"{BRIDGE_PATH}: the anchor is not there exactly once")
        if earlier and text.count(present) != 1:
            raise Refused(f"{BRIDGE_PATH}: the {BRIDGE_FUNCTION} of {earlier} is not there exactly once")
        missing = sorted(global_names_used(BRIDGE_FUNCTION_SOURCE) - module_names(ast.parse(text)) - set(dir(builtins)) - {BRIDGE_FUNCTION})
        if missing:
            raise Refused(f"{BRIDGE_PATH}: {BRIDGE_FUNCTION} needs {', '.join(missing)}, which this file does not define")
        if present is None:
            patched = text.replace(BRIDGE_ANCHOR, "\n\n\n" + BRIDGE_FUNCTION_SOURCE + BRIDGE_ANCHOR[1:], 1)
        else:
            patched = text.replace(present, BRIDGE_FUNCTION_SOURCE, 1)   # in its place: the bytes a fresh patch gives
        if function_source(patched, BRIDGE_FUNCTION) != BRIDGE_FUNCTION_SOURCE:
            raise Refused(f"{BRIDGE_PATH}: the inserted function does not read back")
        # .orig keeps the file as it was before this patch first wrote it; the file an earlier kit left is not that
        # file, so it is not kept (the earlier kit's first run kept the right one)
        writes.append((bridge, raw if present is None else None, patched.encode("utf-8"), stat.S_IMODE(info.st_mode)))
    elif present != BRIDGE_FUNCTION_SOURCE:
        raise Refused(f"{BRIDGE_PATH} already has a different {BRIDGE_FUNCTION}")

    for relative, before, after, diff in GATED:
        target = os.path.join(site_packages, relative)
        raw, info = read(target)
        digest = sha256(raw)
        states = [(before, after, diff)] + [row[1:] for row in ALSO_GATED if row[0] == relative]
        if any(digest == done for _, done, _ in states):
            continue
        state = next((row for row in states if row[0] == digest), None)
        if state is None:
            raise Refused(f"{relative} is neither the release's own file nor this patch's result")
        _, after, diff = state
        patched_bytes = apply_diff(raw.decode("utf-8"), diff).encode("utf-8")
        if sha256(patched_bytes) != after:
            raise Refused(f"{relative}: the result does not have the recorded SHA-256")
        writes.append((target, raw, patched_bytes, stat.S_IMODE(info.st_mode)))

    for target, _, data, _ in writes:
        ast.parse(data.decode("utf-8"), filename=target)
    return writes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tool-dir", action="append", default=[],
                        help="omnigent venv root; repeatable. Defaults are searched when omitted or unmatched.")
    parser.add_argument("--site-packages",
                        help="patch the omnigent in this site-packages directly (tests, build time); "
                             "this bypasses the PI_AGENT_HOME scope guard")
    parser.add_argument("--expected-version", action="append", default=[],
                        help="only patch these omnigent versions; anything else is reported and skipped")
    parser.add_argument("--check", action="store_true", help="report the state and change nothing")
    parser.add_argument("--strict", action="store_true", help="exit non-zero when the patch does not apply (build time)")
    args = parser.parse_args()

    # At runtime an unapplied patch means the page has no Antigravity model menu, never a dead service, so
    # every path exits 0. A build must fail loudly instead: --strict.
    def give_up(message: str) -> int:
        log(message)
        return 1 if args.strict else 0

    expected = args.expected_version or EXPECTED_VERSIONS

    if args.site_packages:
        if not os.path.isdir(args.site_packages):
            return give_up(f"{args.site_packages} is not a directory -- nothing to patch")
        site_packages = args.site_packages
    else:
        roots = [*args.tool_dir, *DEFAULT_ROOTS]
        # A scoped install must never wander into the machine owner's own omnigent: DEFAULT_ROOTS includes
        # ~/.local/share/uv/tools/omnigent, which on a workstation is their live install, not ours. When
        # PI_AGENT_HOME says we are a scoped install, only roots under it are eligible.
        scope = os.environ.get("PI_AGENT_HOME")
        scope = os.path.realpath(scope) if scope else None
        site_packages = None
        for root in roots:
            candidate = find_site_packages(root)
            if not candidate:
                continue
            if scope and not os.path.realpath(candidate).startswith(scope + os.sep):
                log(f"skipping {root}: outside PI_AGENT_HOME ({scope}) -- refusing to patch another install")
                continue
            site_packages = candidate
            log(f"found omnigent under {root}")
            break
        if site_packages is None:
            return give_up(f"no omnigent install under any of {roots} -- nothing to patch")

    versions = installed_versions(site_packages)
    if len(versions) > 1:
        return give_up(f"more than one omnigent-*.dist-info under {site_packages} ({', '.join(versions)}) -- "
                       "cannot tell which release this is; nothing patched")
    version = versions[0] if versions else None
    if version not in expected:
        return give_up(
            f"omnigent {version or 'unknown'} is installed but this patch was made for {expected} -- SKIPPING, "
            f"nothing patched. A newer release needs this patch ported to it first (docs/OMNIGENT-PATCHES.md)."
        )

    try:
        writes = plan(site_packages)
    except (Refused, OSError, UnicodeDecodeError, SyntaxError) as error:
        return give_up(f"not patched: {error} -- leaving every file alone")
    if not writes:
        log(f"omnigent {version}: already patched -- no change")
        return 0
    names = ", ".join(os.path.relpath(target, site_packages) for target, _, _, _ in writes)
    if args.check:
        log(f"omnigent {version} needs the patch ({len(writes)} files: {names}) -- --check, nothing written")
        return 0

    written: list[str] = []
    try:
        for target, pristine, data, mode in writes:
            if pristine is not None:
                if keep_pristine(target + ".orig", pristine, os.lstat(target)):
                    log(f"kept the pristine file as {os.path.basename(target)}.orig")
            write_atomically(target, data, mode)
            written.append(target)
    except (Refused, OSError) as error:
        return give_up(f"stopped part way, at {target}: {error}; the {len(written)} files written so far "
                       "import, and the next run completes the rest")
    log(f"patched omnigent {version} ({len(writes)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
