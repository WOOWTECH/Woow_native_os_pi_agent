# The inject_model_command of omnigent-agy-model-switch-patch.py as it was before the 2026-12-18 rewrite (the text of
# 2026-12-17: one shared deadline, a hint wrapped over rows counts as text, no clearing of what was typed, no check of the
# highlighted row, no check of the model named in agy's answer). tests/omnigent-agy-model-switch-patch.sh runs the same
# scenarios against this text as a CONTROL: they must catch what it did wrong. Nothing installs or imports this file.
def inject_model_command(
    bridge_dir: Path,
    *,
    model: str,
    display_name: str,
    timeout_s: float = 5.0,
) -> None:
    """Select an authenticated catalog model and require agy's confirmation.

    Wait for the exact slash command and matching picker row before Enter so
    a startup notice cannot consume the slash and turn it into a user message.
    Busy panes and existing drafts are left untouched.
    """
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/-]*", model):
        raise ValueError("Antigravity requires a model id from its catalog.")
    if not display_name or any(ord(char) < 32 or ord(char) == 127 for char in display_name):
        raise ValueError("Antigravity requires a valid model display name.")
    deadline = time.monotonic() + timeout_s
    info = _wait_for_tmux_info(bridge_dir, timeout_s=timeout_s)
    socket_path, target = info["socket_path"], info["tmux_target"]
    if not _session_alive(socket_path, target):
        raise RuntimeError("The Antigravity terminal exited; restart the session.")
    pane = _capture_pane(socket_path, target)
    if _AGY_ACTIVE_MARKER in pane:
        raise RuntimeError("Wait until Antigravity is idle before changing its model.")
    # agy hides its idle footer while the input box holds text, so look for a draft
    # before judging idleness: otherwise a draft is reported as "busy".
    draft = _agy_draft_candidate_lines(_agy_input_region(pane))
    if draft and draft != ["Auto mode: edits & safe commands auto-approved (shift+tab to cycle)"]:
        raise RuntimeError(
            "Clear the text in the Antigravity terminal's input box before changing its model."
        )
    if _AGY_IDLE_MARKER not in pane:
        raise RuntimeError("Wait until Antigravity is idle before changing its model.")
    command = f"/model {model}"
    _run_tmux(socket_path, "send-keys", "-t", target, "-l", command)
    while time.monotonic() < deadline:
        pane = _capture_pane(socket_path, target)
        if (
            _agy_draft_candidate_lines(_agy_input_region(pane)) == [command]
            and any(
                line.strip().lstrip(">").strip().endswith(model) and display_name in line
                for line in pane.splitlines()
            )
            and "enter Select" in pane
        ):
            break
        time.sleep(_TMUX_POLL_INTERVAL_S)
    else:
        raise RuntimeError(
            "Antigravity did not show the requested model choice; no command was submitted."
        )
    # agy answers "Model set to <name>" after a change and "Model already set to <name>"
    # when the model was already selected; both confirm the requested model.
    confirmations = (f"Model set to {display_name}", f"Model already set to {display_name}")

    def _confirmed(text: str) -> int:
        return sum(text.count(confirmation) for confirmation in confirmations)

    baseline_confirmations = _confirmed(pane)
    _run_tmux(socket_path, "send-keys", "-t", target, "Enter")
    while time.monotonic() < deadline:
        pane = _capture_pane(socket_path, target)
        if (
            _confirmed(pane) > baseline_confirmations
            and _AGY_IDLE_MARKER in pane
            and not _agy_draft_candidate_lines(_agy_input_region(pane))
        ):
            return
        time.sleep(_TMUX_POLL_INTERVAL_S)
    raise RuntimeError("Antigravity did not confirm the requested model switch.")
