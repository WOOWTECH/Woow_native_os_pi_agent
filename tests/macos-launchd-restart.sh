#!/bin/bash
# `pi-agent restart` on macOS on the ephemeral launchd path (PI_AGENT_LAUNCHD_EPHEMERAL=1: launchctl bootstrap and
# bootout), the path on which a bootstrap right after the bootout failed with "Bootstrap failed: 5: Input/output error"
# and Pi Web stayed stopped (CI run 52060241707), before `pi-agent restart` waited for launchd (0.2.28). The menu bar
# app's own restarts (tests/macos-tray-live.sh) take the user's path (launchctl load -w); this covers the other one.
#
#   INSTALL=… ACCOUNT=… SCRATCH=… LABEL=… EVID=… tests/macos-launchd-restart.sh [ROUNDS]
#
# CI job "Menu bar app" (macos-installer.yml), on the stopped install that tests/macos-installer.mjs kept. Starts it with
# bootstrap, restarts it ROUNDS times (default 3), each time Pi Web must answer again; then, for comparison only (not
# required), the order before the fix: stop and start at once. Leaves the job booted out and Pi Web stopped. Results in
# $EVID/restart-ephemeral.json; exit 1 when a required check fails.
set -u
: "${INSTALL:?}" "${ACCOUNT:?}" "${SCRATCH:?}" "${LABEL:?}" "${EVID:?}"
ROUNDS="${1:-3}"
mkdir -p "$EVID"
RESULTS="$EVID/restart-ephemeral.ndjson"; : > "$RESULTS"
pass=0; fail=0
record() {   # record REQUIRED(1|0) NAME OK(0|1) DETAIL
  local status=PASS
  if [ "$3" != 0 ]; then status=$([ "$1" = 1 ] && echo FAIL || echo INFO); fi
  printf '  %s  %s%s\n' "$status" "$2" "${4:+  ($4)}"
  /usr/bin/python3 -c 'import json,sys; print(json.dumps({"check":sys.argv[1],"ok":sys.argv[2]=="0","required":sys.argv[3]=="1","detail":sys.argv[4]}))' \
    "$2" "$3" "$1" "${4:-}" >> "$RESULTS"
  if [ "$3" = 0 ]; then pass=$((pass + 1)); elif [ "$1" = 1 ]; then fail=$((fail + 1)); fi
}
pa() {
  env -i HOME="$ACCOUNT" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="$SCRATCH/tmp" LANG=en_US.UTF-8 PI_AGENT_HOME="$INSTALL" \
    PI_AGENT_LAUNCHD_LABEL="$LABEL" PI_AGENT_LAUNCHD_EPHEMERAL=1 "$INSTALL/bin/pi-agent" "$@"
}
DOMAIN="gui/$(id -u)"
known() { launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; }
job_pid() { launchctl print "$DOMAIN/$LABEL" 2>/dev/null | awk '$1 == "pid" && $2 == "=" { print $3; exit }'; }
URL="$(pa url)"
answers() { curl -fsS -o /dev/null -m 5 "$URL/api/home" 2>/dev/null; }
wait_answer() { local i=0; while [ "$i" -lt "$1" ]; do answers && return 0; sleep 2; i=$((i + 2)); done; answers; }
wait_gone() { local i=0; while known && [ "$i" -lt 150 ]; do sleep 0.2; i=$((i + 1)); done; ! known; }
now_ms() { /usr/bin/python3 -c 'import time; print(int(time.time() * 1000))'; }
oneline() { printf '%s' "$1" | tr '\n' ' ' | cut -c1-300; }

# The kept install is stopped; make sure launchd does not know the label before the first bootstrap.
if known; then pa stop > /dev/null 2>&1 || true; wait_gone; fi
out="$(pa start 2>&1)"; rc=$?
record 1 "pi-agent start bootstraps the job (ephemeral path)" "$([ "$rc" = 0 ] && known; echo $?)" "exit $rc: $(oneline "$out")"
wait_answer 240 > /dev/null
record 1 "Pi Web answers at $URL" "$(answers; echo $?)"

r=1
while [ "$r" -le "$ROUNDS" ]; do
  before="$(job_pid)"
  t0="$(now_ms)"; out="$(pa restart 2>&1)"; rc=$?; t1="$(now_ms)"
  wait_answer 240 > /dev/null; up=$?; t2="$(now_ms)"
  after="$(job_pid)"
  ok=1
  if [ "$rc" = 0 ] && ! printf '%s' "$out" | grep -q 'Bootstrap failed' && known && [ "$up" = 0 ]; then ok=0; fi
  record 1 "restart $r: exit 0, no \"Bootstrap failed\", the job loaded again, Pi Web answers again" "$ok" \
    "exit $rc in $((t1 - t0)) ms, answering $((t2 - t0)) ms after the start of the restart; output: $(oneline "$out")"
  record 1 "restart $r: a new Pi Web process" "$([ -n "$after" ] && [ "$after" != "$before" ]; echo $?)" "launchd pid ${before:-none} -> ${after:-none}"
  r=$((r + 1))
done

# For comparison only: the order before the fix, bootout then bootstrap at once. It may or may not lose launchd's race on
# this runner; whatever happens is recorded, not required.
out="$( (pa stop; pa start) 2>&1)"; rc=$?
record 0 "for comparison, stop and start at once (the order before 0.2.28)" "$rc" "exit $rc: $(oneline "$out")"

# Leave the job booted out and Pi Web stopped for the next step (the user's path, load -w).
pa stop > /dev/null 2>&1 || true
wait_gone
record 1 "at the end launchd no longer knows the job" "$(! known; echo $?)"
i=0; while answers && [ "$i" -lt 30 ]; do sleep 1; i=$((i + 1)); done
record 1 "Pi Web stopped with it" "$(! answers; echo $?)"

/usr/bin/python3 -c '
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1])]
json.dump({"pass": all(r["ok"] for r in rows if r["required"]), "checks": rows}, open(sys.argv[2], "w"), indent=2)' "$RESULTS" "$EVID/restart-ephemeral.json"
echo
printf 'pi-agent restart on the ephemeral launchd path: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
