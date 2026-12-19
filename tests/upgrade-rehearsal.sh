#!/bin/bash
# Rehearsal of the upgrade that takes a host of v0.2.18 from Omnigent 0.16.0 to 0.23.0: the real uv, the real wheels, the plugin's
# real maintenance guard, and no Omnigent server running. Linux only. AI-written, not reviewed by a person.
#
# Why this exists. Every test of that replacement so far ran with a fake uv (review upgrade-path M3): the plugin's own suites, the
# kit's. The one step that decides whether a v0.2.18 host survives the move to 0.2.19 -- the plugin removing and rebuilding its own
# Omnigent -- was never run with the real tools before a release. This does, in a directory of its own, on a runner.
#
#   old world   what a host of v0.2.18 has: that release's bin/ files, its plugin (0.3.44, from git at $UPGRADE_OLD_COMMIT, the sha256
#               of that commit's lib/pins.sh checked) patched by that release's patches in the installer's order, and the Omnigent 0.16.0
#               that this plugin installs itself with `pi-omnigent install-dependencies` and the pinned uv (uv 0.12.10, by the
#               installer's own ensure_uv). Each scenario builds its own, in <DIR>/<scenario>/pi-agent, and deletes it afterwards.
#   new world   this checkout: its bin/ files, the plugin that lib/pins.sh pins (sha256 checked) patched in the same order,
#               omnigent/requirements.lock as install.sh keeps it, so that pi-agent-env.sh hands it to the plugin as
#               PI_OMNIGENT_UV_CONSTRAINTS exactly as on a host. What the kit's own patches add to a plugin is part of what is run.
#   upgrade     `pi-omnigent install-dependencies --update` (the same replacement a start of Pi Web does by itself when it finds the drift).
#
#   tests/upgrade-rehearsal.sh [DIRECTORY]
#
# DIRECTORY must not exist yet, or be empty (default: a new directory under ${RUNNER_TEMP:-${TMPDIR:-/tmp}}). Nothing outside it is
# touched: every command of a world runs under `env -i` with PI_AGENT_HOME, HOME and the plugin's state inside the world, and nothing
# of the caller's PI_AGENT_*, PI_OMNIGENT_*, UV_*, XDG_* or PATH reaches it. Needs git (the 0.2.18 commit must be in the clone: in
# GitHub Actions `fetch-depth: 0`), node 20 or newer on PATH, python3, curl, setsid, network access to github.com, pypi.org and
# files.pythonhosted.org, and about 2.5 GB of disk (1.4 GB of it at the peak of one scenario, more with a plugin that keeps a copy
# aside while it replaces) and 5 to 10 minutes per scenario. Progress and results go to stdout, the logs to <DIRECTORY>/logs.
#
# SCENARIOS (UPGRADE_SCENARIOS, default "A B")
#
#   A  clean replacement. Exit status 0, ok, `upgrade` says applied from 0.16.0 to 0.23.0; Omnigent 0.23.0 runs, with every pin of the
#      lock and psutil, httpx and PyYAML; the plugin's maintenance guard passes, also when run again on its own; the kit's patches are
#      in place; the old copy is KEPT as the way back (the plugin build that lib/pins.sh pins): it is the one thing beside
#      the environment, `uv/tools/omnigent.previous`, file for file as the old environment was, with `replace/previous.json` and a
#      `previousOmnigent` in `pi-omnigent status`; no omnigent 0.16.0 is left anywhere else outside uv's cache and no aside copy
#      is; a second `install-dependencies` finds nothing to do and leaves the kept copy alone.
#      Run against plugin 0.3.46-antigravity.0 (the build that lib/pins.sh pins, the code of the last build of 0.3.45; its source commit is in
#      candidate-packages/manifest.json) this is expected to PASS.
#
#   B  the download fails after the resolution. The index (tests/upgrade_rehearsal_index.py) serves every page and every file's
#      metadata, so uv resolves, and then refuses the wheel of omnigent 0.23.0 after UPGRADE_STALL_SECONDS (default 20): the shape of a
#      CDN that returns 404, a connection that dies, a timeout. Asserted: during the download, and after the failure, the OLD
#      environment still works (Omnigent 0.16.0, the same files, byte for byte, the same commands); the command fails, with ok false;
#      its output says why (the download failed: UPGRADE_REASON_PATTERN) and that the old Omnigent was kept (UPGRADE_KEPT_PATTERN);
#      nothing is left behind; and a retry with a healthy index ends with 0.23.0.
#      EXPECTED TO PASS against plugin 0.3.46-antigravity.0 as vendored now (source commit in candidate-packages/manifest.json): it downloads
#      first (the cache is warmed with `uv pip install --target`, hash-checked when the lock is hash-locked), sets the old
#      environment aside, installs offline, and puts the old environment back when anything fails. It FAILS against 0.3.44 and
#      against the first candidate of 0.3.45 (source commit beda9dd, sha256 916b3f2c...), which replaced with
#      `uv tool install --force`: uv removes the working environment before it downloads anything, so every failure, kill or
#      timeout of the download left a host with no Omnigent (review upgrade-path F1; measured with uv 0.12.10). Which plugin
#      versions are known to lack the restore is UPGRADE_PLUGINS_WITHOUT_RESTORE (0.3.44; a failure of B is then labelled as the
#      known gap and not as a regression); the first candidate of 0.3.45 shared its version string with the final build, so it
#      is only ever rehearsed with UPGRADE_NEW_PLUGIN_TGZ, which is never labelled. B carries assumptions about that mechanism:
#      the old environment is untouched while the download runs, and a failed run reports the cause and that the old Omnigent
#      stays. Where a wording differs, set the two patterns.
#
# MORE SCENARIOS, for a person to run by hand: UPGRADE_SCENARIOS="G1 G2 G3 G4 K R1 R2 R3" (the CI job runs A and B only, one invocation each).
# Each builds its own old world and puts the new kit and plugin over it, as A and B do, and deletes both when it ends; the scenarios
# are written against the plugin that lib/pins.sh pins (its source commit is in candidate-packages/manifest.json), which keeps the old
# copy of Omnigent beside the new one, so a replacement that ended is checked with that copy kept, file for file.
#
#   G1  the network is cut: HTTPS_PROXY, HTTP_PROXY and ALL_PROXY (both spellings) point at a port where nothing listens, and the uv
#       cache is removed first. The command fails within 240 s with ok false, says why (UPGRADE_REASON_PATTERN) and that the old
#       Omnigent was kept (UPGRADE_KEPT_PATTERN); the old environment is file for file as it was, with nothing beside it; with the
#       network back an `install-dependencies --update` ends on 0.23.0 (exit 0, ok, every pin of the lock, the guard verified).
#   G2  SIGKILL to the whole process group while the packages are downloading (the index of B holds the wheel of omnigent 0.23.0 back
#       for 240 s): status 137, no process of the group left, the old environment file for file; the next plain
#       `install-dependencies` leaves a whole environment, the old one or the new one; an `--update` after it ends on 0.23.0 (on a host
#       that is on 0.23.0 already it is a reinstall, and what the plugin then does with the kept copy is only reported).
#   G3  SIGKILL after uv has installed the new copy and before the old copy is dropped (the old copy is aside, uv's receipt is
#       written). The next plain `install-dependencies` finishes the replacement (step `recovery` `committed`): 0.23.0, every pin, the
#       guard verified, the old copy kept; a further run finds nothing to do.
#   G4  the index goes away at the moment the old copy has been set aside. The replacement still succeeds, because the install after
#       the download is offline: exit 0, `upgrade` applied from 0.16.0 to 0.23.0, the guard verified, the old copy kept.
#   K   SIGKILL UPGRADE_K_DELAY seconds (1.0) after the old copy was set aside, sent by a parent that does not collect the killed
#       command for UPGRADE_K_HOLD seconds (90): tests/upgrade_rehearsal_zombie_parent.py. The owner of the plugin's lock is then a
#       zombie (state Z) while the next plain run starts and while it ends. Asserted: that run does not answer OPERATION_BUSY, exits 0,
#       puts the old copy back (step `recovery` `restored`) and leaves a whole environment (a plugin that tries again at once ends on
#       0.23.0 in the same run); when the zombie is gone a plain run works as well; an `--update` ends on 0.23.0.
#       UPGRADE_K_EXPECT=busy is the control for a plugin that does not free the lock of a killed command: the first plain run must
#       then answer OPERATION_BUSY while the old copy is still aside, and the run after the zombie's end must work.
#
#
#   R1  `pi-omnigent repair --rollback` stopped at every change it makes (the way back to the kept copy, for the plugin that lib/pins.sh
#       pins: it records its request, the hold of the newer release, before the first copy moves). A world with the replacement done and the
#       old copy kept is copied once; a first rollback that is not stopped counts the changes that the plugin's command makes to files
#       below its state directory (tests/upgrade_rehearsal_crash_at.mjs, loaded with NODE_OPTIONS=--import into the plugin's own
#       command: mkdir, rename, unlink, rm, symlink, write and an open for writing; it counts, and when told to it sends SIGKILL to
#       its process just before change number N, which is a dead process: nothing runs after it) and is checked as the way back (the
#       old environment is live, file for file, the guard accepts it, nothing is kept, the newer release is held back, a second
#       --rollback answers ROLLBACK_UNAVAILABLE, a plain start does not install the newer release, --update does and keeps the old
#       copy again). Then, for every N from 1 to the count, the copy of the world is put back, the rollback is killed before change N,
#       the picture right after the kill is printed, and a plain `install-dependencies` (the next start of Pi Web) follows. Asserted at
#       every N: the start exits 0 with ok, asks the index for nothing (the index of the scenario logs every request: nothing is
#       downloaded or installed), and leaves exactly one of two things, never a third: NO CHANGE (the new copy live, the old one kept
#       under `omnigent.previous` with `replace/previous.json` byte for byte as it was before the rollback: from the old release, to the
#       new one, the same keptAt, no request recorded, no journal) or THE ROLLBACK DONE (the old environment live, file for file, the
#       guard accepts it, nothing kept, the newer release held back with the reason rollback-requested from the old release to the
#       new one, no journal). A rollback that the next start undoes (the newer release installed again) shows as the index being asked,
#       and as a kept copy with another record. The count is 34 (the plugin's own sweep on test doubles counts 43); a sweep is about
#       30 s a point (UPGRADE_R1_POINTS="3 17" runs only those points). A kill that lands between the making of the directory of the
#       plugin's operation lock and its owner.json, or between the removal of its owner.json and of the directory (the last change of
#       a rollback), leaves a lock that the next start treats as alive for 60 s (it answers busy and changes nothing; the scenario
#       checks that, waits and starts again). The temporary file of an atomic write that was killed before its rename is a leftover that is
#       ignored as a state, and listed in the log of its point.
#
#   R2  the old copy cannot be kept after the new one was accepted. The record of the kept copy cannot be written because
#       `replace/previous.json` is a directory that is not empty. Asserted: `install-dependencies --update` exits 0 with ok, the new
#       copy works (every pin, the guard), and it REPORTS what could not be done (a step `keep` that failed and a warning that the old
#       copy still waits beside the tool folder and that `repair --rollback` is not available until then); the old copy is there as
#       `omnigent.aside`, file for file, with its journal; `pi-omnigent status` says that the replacement is unfinished; `repair
#       --rollback` answers that a replacement is not finished (OMNIGENT_UPGRADE_PENDING, not ROLLBACK_UNAVAILABLE) and changes
#       nothing; an explicit `--update` is refused before anything is downloaded (the index sees no request) with the reason copy-waiting
#       (the earlier replacement is not finished), and changes nothing; the next plain start, the cause still there, finishes in favour of
#       the new copy and says again that the old one could not be kept; with the cause gone the next start keeps it
#       (`omnigent.previous`, `previous.json` from the old release to the new one), and `--rollback` then goes back.
#
#   R3  an explicit `--update` on an install that is on 0.23.0 already, with the old 0.16.0 copy kept. Asserted: the command ends
#       whole (exit 0, ok, every pin, the guard); the kept copy is still the old environment, file for file; its record
#       (`replace/previous.json`) is byte for byte what it was, so that the window of 7 days is the same (`since` and `until` of
#       `pi-omnigent status` as before); nothing of the copy that the reinstall replaced is left (no aside copy, no discarded one, no
#       journal); a plain start after it leaves the kept copy alone; and `--rollback` still goes back to 0.16.0.
#
# DONE BY HAND ONLY, no script is kept (docs/TESTING.md has what each measured on 2026-12-18 against the plugin's source commit d23a1eb;
# A and R3 now check part of L, and the first run of R1 is M with the plugin that lib/pins.sh pins now; N has no script):
#   L  the kept copy. After a replacement the old environment is kept, file for file (A and B check that), with `replace/previous.json`
#      (A checks `from` and `to`; L also read `schema`, `keptAt` and `links`) and `pi-omnigent status` shows `previousOmnigent` (A checks
#      the version, `replacedBy` and the command; L also checked that `since` and `until` are exactly 604,800 s = 7 days apart); the
#      doctor's `omnigent` check stays ok and reports `previous.version`; a plain `install-dependencies` leaves the copy; with
#      `keptAt` edited to 8 days ago the next plain run lets it go.
#   M  `pi-omnigent repair --rollback`: refused while a process runs from the new copy (OMNIGENT_UPGRADE_PENDING, naming what runs,
#      nothing changed); with none, in about 4 s the old environment is back file for file and the guard verifies it, no copy and no
#      record are kept, the update is held back with the reason `rollback-requested`; a second `--rollback` answers
#      ROLLBACK_UNAVAILABLE; a plain `install-dependencies` does not update (step `omnigent update blocked`); `--update` goes to
#      0.23.0 again and keeps the old copy again.
#   N  a host that connects from the new copy: `connect` to a port where nothing listens fails with SERVER_UNREACHABLE, the kept copy
#      stays, and the error that is left says that `pi-omnigent repair --rollback` puts the old copy back; `connect` to a real
#      Omnigent 0.23.0 server on the loopback interface (accounts auth) succeeds, the host runs from the new copy, and the plugin lets
#      the kept copy and its record go (`--rollback` then answers ROLLBACK_UNAVAILABLE).
#
# NOT COVERED by any scenario: SIGTERM of the command in the middle of the download or of the install (G2 and G3 send SIGKILL),
# `pi-omnigent repair --update` and the whole thing on a Mac, a running host or a process that runs from the old environment (N was
# done by hand; R1 runs the way back with no host and nothing running from either copy), and the dependency set of a real host (the old world is built from the lock of v0.2.18, so only four
# pins differ from the new one; UPGRADE_OLD_RESOLUTION=fresh resolves the old pins afresh, as a host did, 45 of 94 differed on
# 2026-12-18, but then the old world moves with PyPI).
#
# Exit status: 0 every selected scenario passed; 1 an assertion failed (the lines starting with FAIL say which); 2 the rehearsal could
# not be set up (a world could not be built, no clone of the commit, no network): that says nothing about the code under test.
#
# Settings (environment): UPGRADE_SCENARIOS (A B G1 G2 G3 G4 K R1 R2 R3, default "A B"), UPGRADE_OLD_COMMIT (default the commit of v0.2.18),
# UPGRADE_OLD_RESOLUTION (locked|fresh), UPGRADE_STALL_SECONDS, UPGRADE_TIMEOUT_SECONDS (per command, 900), UPGRADE_MIN_FREE_MB (the
# scenario does not start below it, 3000), UPGRADE_REASON_PATTERN, UPGRADE_KEPT_PATTERN (egrep, case-insensitive),
# UPGRADE_PLUGINS_WITHOUT_RESTORE, for K: UPGRADE_K_DELAY (seconds from the set-aside of the old copy to the SIGKILL, 1.0),
# UPGRADE_K_HOLD (seconds that the parent leaves the killed command uncollected, 90), UPGRADE_K_EXPECT (free|busy, free) and
# UPGRADE_ZOMBIE_PARENT (the parent's program, default tests/upgrade_rehearsal_zombie_parent.py), for R1: UPGRADE_CRASH_AT (the program
# that kills the plugin's command, default tests/upgrade_rehearsal_crash_at.mjs) and UPGRADE_R1_POINTS (the numbers of the changes
# before which it is killed, default all of them), UPGRADE_KEEP=1 (keep
# the worlds of the scenarios, for a look afterwards; the logs are always kept), and UPGRADE_NEW_PLUGIN_TGZ=FILE: rehearse this
# plugin archive as the new one, before lib/pins.sh pins it (the kit's patches are applied to it as to a pinned one; its sha256 is
# printed and not compared with any pin; scenario B is then judged without the "known gap" label, whatever its version).
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

OLD_COMMIT="${UPGRADE_OLD_COMMIT:-1c49d2a32c74827979b516e4402ec728f2c28217}"
SCENARIOS="${UPGRADE_SCENARIOS:-A B}"
OLD_RESOLUTION="${UPGRADE_OLD_RESOLUTION:-locked}"
STALL_SECONDS="${UPGRADE_STALL_SECONDS:-20}"
TIMEOUT_SECONDS="${UPGRADE_TIMEOUT_SECONDS:-900}"
MIN_FREE_MB="${UPGRADE_MIN_FREE_MB:-3000}"
REASON_PATTERN="${UPGRADE_REASON_PATTERN:-download|404|not found|HTTP}"
KEPT_PATTERN="${UPGRADE_KEPT_PATTERN:-kept|keeps|restored|unchanged|still|previous|intact|in place|remains|stays|rolled back}"
WITHOUT_RESTORE="${UPGRADE_PLUGINS_WITHOUT_RESTORE:-0.3.44-antigravity.0}"
KEEP="${UPGRADE_KEEP:-0}"
K_DELAY="${UPGRADE_K_DELAY:-1.0}"
K_HOLD="${UPGRADE_K_HOLD:-90}"
K_EXPECT="${UPGRADE_K_EXPECT:-free}"
ZOMBIE_PARENT="${UPGRADE_ZOMBIE_PARENT:-$REPO/tests/upgrade_rehearsal_zombie_parent.py}"
CRASH_AT="${UPGRADE_CRASH_AT:-$REPO/tests/upgrade_rehearsal_crash_at.mjs}"
KNOWN_SCENARIOS="A B G1 G2 G3 G4 K R1 R2 R3"

say() { printf '%s\n' "$*"; }
die() { printf 'upgrade-rehearsal: %s\n' "$*" >&2; exit 2; }

[ "$(uname -s)" = Linux ] || die "Linux only"
for tool in git node python3 curl setsid timeout sha256sum tar; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is needed and not on PATH"
done
case "$OLD_RESOLUTION" in locked|fresh) ;; *) die "UPGRADE_OLD_RESOLUTION is locked or fresh" ;; esac
[ -n "$SCENARIOS" ] || die "UPGRADE_SCENARIOS names no scenario (one or more of: $KNOWN_SCENARIOS)"
for scenario in $SCENARIOS; do
  case " $KNOWN_SCENARIOS " in *" $scenario "*) ;; *) die "unknown scenario '$scenario' (one or more of: $KNOWN_SCENARIOS)" ;; esac
done
case "$K_EXPECT" in free|busy) ;; *) die "UPGRADE_K_EXPECT is free or busy" ;; esac
case "$K_DELAY" in ''|*[!0-9.]*) die "UPGRADE_K_DELAY is a number of seconds (like 1.0)" ;; esac
case "$K_HOLD" in ''|*[!0-9]*) die "UPGRADE_K_HOLD is a whole number of seconds (like 90)" ;; esac
case " $SCENARIOS " in *" K "*) [ -f "$ZOMBIE_PARENT" ] || die "no $ZOMBIE_PARENT (UPGRADE_ZOMBIE_PARENT): scenario K needs it" ;; esac
case " $SCENARIOS " in *" R1 "*) [ -f "$CRASH_AT" ] || die "no $CRASH_AT (UPGRADE_CRASH_AT): scenario R1 needs it" ;; esac
NODE="$(command -v node)"
NODE_MAJOR="$("$NODE" -p 'process.versions.node.split(".")[0]')"
[ "$NODE_MAJOR" -ge 20 ] 2>/dev/null || die "node 20 or newer is needed (found $("$NODE" --version))"
git -C "$REPO" cat-file -e "$OLD_COMMIT^{commit}" 2>/dev/null \
  || die "commit $OLD_COMMIT (the release that the old world is built from) is not in this clone; fetch the whole history (fetch-depth: 0)"

# ---- a directory that is ours ---------------------------------------------------------------------------------------------
WORK="${1:-}"
if [ -z "$WORK" ]; then
  WORK="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/pi-agent-upgrade-rehearsal.XXXXXX")" || die "cannot create a directory"
elif [ -e "$WORK" ]; then
  [ -d "$WORK" ] && [ -z "$(ls -A "$WORK")" ] || die "$WORK exists and is not an empty directory; give a new one"
else
  mkdir -p "$WORK" || die "cannot create $WORK"
fi
WORK="$(cd "$WORK" && pwd -P)"
LOGS="$WORK/logs"
mkdir -p "$LOGS" "$WORK/seed" "$WORK/old-kit" "$WORK/old-pins/lib" "$WORK/tmp"

PIDS=()          # process groups started here, stopped at the end
remove_tree() {  # remove_tree PATH: only below the directory of this run, and never that directory itself
  case "$1" in
    "$WORK"/?*) case "$1" in *..*) return 0 ;; esac; rm -rf -- "$1" ;;
  esac
}
cleanup() {
  local pid
  for pid in ${PIDS[@]+"${PIDS[@]}"}; do kill -TERM -- "-$pid" 2>/dev/null; done
  [ "${#PIDS[@]}" -gt 0 ] && sleep 1       # the parent of scenario K kills the group of its command when it is told to stop
  for pid in ${PIDS[@]+"${PIDS[@]}"}; do kill -KILL -- "-$pid" 2>/dev/null; done
  if [ "$KEEP" != 1 ]; then
    local scenario
    for scenario in $KNOWN_SCENARIOS; do remove_tree "$WORK/$scenario"; done
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---- pins: the new ones from this checkout, the old ones from the commit ---------------------------------------------------------
# shellcheck source=../lib/pins.sh
. "$REPO/lib/pins.sh"
NEW_PLUGIN_VERSION="$PIN_OMNIGENT_PLUGIN_VERSION"; NEW_PLUGIN_SHA="$PIN_OMNIGENT_PLUGIN_SHA256"; NEW_OMNIGENT="$PIN_OMNIGENT_VERSION"
NEW_PLUGIN_TGZ="${PIN_OMNIGENT_PLUGIN_TGZ#file://}"; NEW_UV="$PIN_UV_VERSION"
git -C "$REPO" show "$OLD_COMMIT:lib/pins.sh" > "$WORK/old-pins/lib/pins.sh" || die "no lib/pins.sh at $OLD_COMMIT"
read -r OLD_PLUGIN_VERSION OLD_PLUGIN_SHA OLD_OMNIGENT OLD_UV < <(
  bash -c '. "$1"; printf "%s %s %s %s\n" "$PIN_OMNIGENT_PLUGIN_VERSION" "$PIN_OMNIGENT_PLUGIN_SHA256" "$PIN_OMNIGENT_VERSION" "$PIN_UV_VERSION"' _ "$WORK/old-pins/lib/pins.sh"
) || die "could not read the pins of $OLD_COMMIT"
[ -n "$OLD_PLUGIN_VERSION" ] && [ -n "$OLD_OMNIGENT" ] || die "the pins of $OLD_COMMIT are not readable"
[ "$OLD_UV" = "$NEW_UV" ] || say "note: the old release pinned uv $OLD_UV, this checkout $NEW_UV; both worlds use $NEW_UV"
case "$NEW_PLUGIN_TGZ" in /*) [ -f "$NEW_PLUGIN_TGZ" ] || die "no $NEW_PLUGIN_TGZ" ;; *) die "PIN_OMNIGENT_PLUGIN_TGZ is not a file: URL ($PIN_OMNIGENT_PLUGIN_TGZ)" ;; esac
CANDIDATE=0
if [ -n "${UPGRADE_NEW_PLUGIN_TGZ:-}" ]; then   # a plugin that lib/pins.sh does not pin (yet): rehearse it before it is vendored
  [ -f "$UPGRADE_NEW_PLUGIN_TGZ" ] || die "no $UPGRADE_NEW_PLUGIN_TGZ (UPGRADE_NEW_PLUGIN_TGZ)"
  NEW_PLUGIN_TGZ="$(cd "$(dirname "$UPGRADE_NEW_PLUGIN_TGZ")" && pwd -P)/$(basename "$UPGRADE_NEW_PLUGIN_TGZ")"
  NEW_PLUGIN_SHA="$(sha256sum "$NEW_PLUGIN_TGZ" | cut -d' ' -f1)"
  NEW_PLUGIN_VERSION="$(tar -xzOf "$NEW_PLUGIN_TGZ" --wildcards '*/package.json' 2>/dev/null | "$NODE" -p 'JSON.parse(require("fs").readFileSync(0, "utf8")).version')" \
    || die "$NEW_PLUGIN_TGZ has no package.json"
  CANDIDATE=1
  say "note: the plugin is $NEW_PLUGIN_TGZ (UPGRADE_NEW_PLUGIN_TGZ), version $NEW_PLUGIN_VERSION, sha256 $NEW_PLUGIN_SHA: not the one that lib/pins.sh pins"
fi
git -C "$REPO" archive "$OLD_COMMIT" rootfs/bin | tar -x -C "$WORK/old-kit" || die "could not read rootfs/bin of $OLD_COMMIT"
git -C "$REPO" show "$OLD_COMMIT:vendor/omnigent-requirements.lock" > "$WORK/old-kit/omnigent-requirements.lock" || die "no lock at $OLD_COMMIT"
git -C "$REPO" show "$OLD_COMMIT:candidate-packages/woowtech-pi-omnigent-plugin-$OLD_PLUGIN_VERSION.tgz" > "$WORK/old-kit/plugin.tgz" \
  || die "plugin $OLD_PLUGIN_VERSION is not in git at $OLD_COMMIT"
[ "$(sha256sum "$WORK/old-kit/plugin.tgz" | cut -d' ' -f1)" = "$OLD_PLUGIN_SHA" ] || die "plugin $OLD_PLUGIN_VERSION of $OLD_COMMIT does not match the sha256 of its lib/pins.sh"
[ "$(sha256sum "$NEW_PLUGIN_TGZ" | cut -d' ' -f1)" = "$NEW_PLUGIN_SHA" ] || die "$NEW_PLUGIN_TGZ does not match the sha256 of lib/pins.sh"

if [ "$CANDIDATE" = 1 ]; then NEW_LABEL="the kit of this checkout with the plugin archive $NEW_PLUGIN_TGZ (plugin $NEW_PLUGIN_VERSION, sha256 $NEW_PLUGIN_SHA, omnigent $NEW_OMNIGENT)"
else NEW_LABEL="this checkout (plugin $NEW_PLUGIN_VERSION, omnigent $NEW_OMNIGENT)"; fi
say "upgrade-rehearsal: old world $OLD_COMMIT (plugin $OLD_PLUGIN_VERSION, omnigent $OLD_OMNIGENT, $OLD_RESOLUTION), new world: $NEW_LABEL"
say "upgrade-rehearsal: node $("$NODE" --version), $(python3 --version 2>&1), directory $WORK"

# ---- the pinned uv, once: the installer's own ensure_uv, sha256 from lib/pins.sh ----------------------------------------------------
say "upgrade-rehearsal: uv $NEW_UV by ensure_uv of install.sh"
env -i PATH=/usr/bin:/bin HOME="$WORK/seed/home" PI_AGENT_HOME="$WORK/seed/pi-agent" TMPDIR="$WORK/tmp" \
  bash -c 'mkdir -p "$HOME"; . "$1"; mkdirs; ensure_uv' _ "$REPO/install.sh" > "$LOGS/uv-seed.log" 2>&1 \
  || { tail -20 "$LOGS/uv-seed.log" >&2; die "could not install uv $NEW_UV (see $LOGS/uv-seed.log)"; }
UV_SEED="$WORK/seed/pi-agent/bin/uv"
[ "$("$UV_SEED" --version | awk '{print $2}')" = "$NEW_UV" ] || die "$UV_SEED does not report $NEW_UV"

# ---- helpers -------------------------------------------------------------------------------------------------------------------
WENV=()
world_env() {   # world_env PI: the whole environment of a command in a world (env -i adds nothing else)
  WENV=(-i "PATH=$1/bin:$1/node/bin:/usr/bin:/bin" "HOME=$1/home" "TMPDIR=$1/tmp" "LANG=C.UTF-8" "PI_AGENT_HOME=$1")
}
run_in() {      # run_in PI [NAME=VALUE ...] -- COMMAND [ARGS ...]
  local pi="$1" extra=(); shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do extra+=("$1"); shift; done
  shift
  world_env "$pi"
  env "${WENV[@]}" ${extra[@]+"${extra[@]}"} "$@"
}
jfield() {      # jfield FILE DOTTED.PATH: the value (a string as it is, anything else as JSON), or <missing>
  python3 -I -B - "$1" "$2" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
    for part in sys.argv[2].split('.'):
        value = value[int(part)] if isinstance(value, list) else value[part]
except Exception:
    print('<missing>')
    raise SystemExit(0)
print(value if isinstance(value, str) else json.dumps(value))
PYEOF
}
manifest() {    # manifest DIR OUTFILE: every file below DIR with mode and sha256, every link with its target (no __pycache__)
  python3 -I -B - "$1" "$2" <<'PYEOF'
import hashlib, os, stat, sys
root, out = sys.argv[1], sys.argv[2]
rows = []
for base, dirs, files in os.walk(root):
    dirs[:] = sorted(d for d in dirs if d != '__pycache__')
    for name in sorted(dirs + files):
        path = os.path.join(base, name)
        info = os.lstat(path)
        rel = os.path.relpath(path, root)
        if stat.S_ISLNK(info.st_mode):
            rows.append('%s\tlink\t%s' % (rel, os.readlink(path)))
        elif stat.S_ISDIR(info.st_mode):
            rows.append('%s\tdir' % rel)
        elif stat.S_ISREG(info.st_mode):
            digest = hashlib.sha256()
            with open(path, 'rb') as handle:
                for chunk in iter(lambda: handle.read(1 << 20), b''):
                    digest.update(chunk)
            rows.append('%s\tfile\t%o\t%s' % (rel, info.st_mode & 0o7777, digest.hexdigest()))
        else:
            rows.append('%s\tother\t%o' % (rel, info.st_mode))
rows.sort()
with open(out, 'w', encoding='utf-8') as handle:
    handle.write('\n'.join(rows) + '\n')
print(len(rows))
PYEOF
}
report_text() {   # report_text JSON ERR: what the command says to a person: the issues, the warnings, the upgrade note, and stderr
  python3 -I -B - "$1" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception:
    value = {}
for key in ('issues', 'warnings'):
    for item in value.get(key) or []:
        print(item if isinstance(item, str) else json.dumps(item))
if value.get('upgrade'):
    print('upgrade: ' + json.dumps(value['upgrade']))
for key in ('error', 'reason', 'message'):
    if value.get(key):
        print('%s: %s' % (key, value[key] if isinstance(value[key], str) else json.dumps(value[key])))
issue = value.get('issue')
if isinstance(issue, dict):       # the answer of a refused `repair --rollback`: its code, its message and its details
    print('issue: %s' % issue.get('code'))
    for key in ('message', 'details'):
        for item in (issue[key] if isinstance(issue.get(key), list) else [issue.get(key)] if issue.get(key) else []):
            print(item if isinstance(item, str) else json.dumps(item))
    hints = issue.get('hints')
    if isinstance(hints, dict) and hints.get('en'):
        print(hints['en'])
PYEOF
  [ -f "$2" ] && cat "$2"
  return 0
}
names_in() { ls -A "$1" 2>/dev/null | sort | tr '\n' ' '; }
free_mb() { df -Pm "$WORK" | awk 'NR == 2 { print $4 }'; }

PASS=0; FAIL=0; SC=""; FAILED=()
pass() { PASS=$((PASS + 1)); SC_PASS=$((SC_PASS + 1)); printf '  ok    %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); SC_FAIL=$((SC_FAIL + 1)); FAILED+=("$SC: $*"); printf '  FAIL  %s\n' "$*"; }
check() { local what="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi; }
expect_equal() { if [ "$2" = "$3" ]; then pass "$1 ($2)"; else fail "$1: wanted '$3', found '$2'"; fi; }
tail_of() { [ -f "$1" ] && tail -n "${2:-15}" "$1" | sed 's/^/        | /'; }

# ---- a world ---------------------------------------------------------------------------------------------------------------------
# What a host has: pi-omnigent and its environment script, the patch files, the pinned uv, node, the plugin, the lock. The
# engine wrappers (claude, codex, pi, agy) are not put there: the plugin would then want tmux for them, and they have nothing to do
# with replacing Omnigent.
put_kit_files() {   # put_kit_files PI old|new
  local pi="$1" kind="$2" source f
  if [ "$kind" = old ]; then source="$WORK/old-kit/rootfs/bin"; else source="$REPO/rootfs/bin"; fi
  mkdir -p "$pi/bin" "$pi/omnigent"
  for f in "$source/pi-omnigent" "$source/pi-agent-env.sh" "$source"/omnigent-*; do
    [ -f "$f" ] || die "no $f"
    cp -p "$f" "$pi/bin/$(basename "$f")" || die "cannot copy $f"
  done
  if [ "$kind" = old ]; then cp "$WORK/old-kit/omnigent-requirements.lock" "$pi/omnigent/requirements.lock"
  else cp "$REPO/vendor/omnigent-requirements.lock" "$pi/omnigent/requirements.lock"; fi
  chmod 0644 "$pi/omnigent/requirements.lock"
}
put_plugin() {      # put_plugin PI old|new: install.sh's stage_fetch, then the patches in its order (apply_host_name_guard, apply_model_options_hook)
  local pi="$1" kind="$2" tgz plugin="$1/plugins/pi-omnigent-plugin" patch version
  if [ "$kind" = old ]; then tgz="$WORK/old-kit/plugin.tgz"; version="$OLD_PLUGIN_VERSION"; else tgz="$NEW_PLUGIN_TGZ"; version="$NEW_PLUGIN_VERSION"; fi
  remove_tree "$plugin"
  mkdir -p "$plugin" || die "cannot create $plugin"
  tar xzf "$tgz" --strip-components=1 -C "$plugin" || die "cannot unpack $tgz"
  [ "$("$NODE" -p 'require(process.argv[1]).version' "$plugin/package.json")" = "$version" ] || die "$tgz is not plugin $version"
  for patch in omnigent-plugin-host-name-guard-patch.mjs omnigent-plugin-model-options-hook-patch.mjs; do
    run_in "$pi" -- node "$pi/bin/$patch" "$plugin" > "$LOGS/$SC-$kind-$patch.log" 2>&1 || say "  note: $patch exited non-zero (see $LOGS/$SC-$kind-$patch.log)"
  done
  grep -q 'model-options-hook (Woow native installer)' "$plugin/src/installer.mjs" \
    || die "the kit's hook patch did not apply to plugin $version (version gate? see $LOGS/$SC-$kind-omnigent-plugin-model-options-hook-patch.mjs.log)"
  if [ "$kind" = new ]; then
    grep -q 'uv-constraints (Woow native installer)' "$plugin/src/installer.mjs" \
      || die "the kit's constraints edit did not apply to plugin $version: the lock would not reach uv (see $LOGS/$SC-$kind-omnigent-plugin-model-options-hook-patch.mjs.log)"
  fi
}
make_old_world() {  # make_old_world PI
  local pi="$1"
  mkdir -p "$pi/bin" "$pi/node/bin" "$pi/plugins" "$pi/data" "$pi/home" "$pi/tmp"
  ln -sf "$NODE" "$pi/node/bin/node"
  cp -p "$UV_SEED" "$pi/bin/uv"
  put_kit_files "$pi" old
  put_plugin "$pi" old
}
upgrade_kit() {     # upgrade_kit PI: what the installer does to a host that it upgrades; uv, node, data and home stay
  put_kit_files "$1" new
  put_plugin "$1" new
}

STATE=""; TOOL=""; LAUNCHER=""
set_paths() { STATE="$1/data/omnigent-plugin"; TOOL="$STATE/uv/tools/omnigent"; LAUNCHER="$STATE/bin/omnigent"; }
in_world() { run_in "$PI" PYTHONDONTWRITEBYTECODE=1 -- "$@"; }    # a program of the world, under the world's environment and no other
tool_version() {    # the version that the tool environment reports for omnigent, or nothing
  in_world "$TOOL/bin/python" -I -B -c 'import importlib.metadata as m; print(m.version("omnigent"))' 2>/dev/null
}
launcher_version() { in_world "$LAUNCHER" --version 2>&1; }
pins_differ() {     # pins_differ LOCK: the packages of the tool environment that are not at the version the lock names
  in_world "$TOOL/bin/python" -I -B - "$1" <<'PYEOF'
import importlib.metadata as m, platform, re, sys
norm = lambda name: re.sub(r'[-_.]+', '-', name).lower()
here = {'platform_machine': platform.machine(), 'sys_platform': sys.platform}
def clause(text):       # the lock marks its two Intel-Mac pins with `platform_machine == 'x86_64' and sys_platform == 'darwin'` and its negation
    found = re.fullmatch(r"(\w+)\s*(==|!=)\s*'([^']*)'", text.strip())
    if not found or found.group(1) not in here:
        raise SystemExit('a marker of the lock is not understood: ' + text)
    return (here[found.group(1)] == found.group(3)) == (found.group(2) == '==')
def applies(marker):
    return any(all(clause(c) for c in alternative.split(' and ')) for alternative in marker.split(' or '))
want = {}
for line in open(sys.argv[1], encoding='utf-8'):
    found = re.match(r'^([A-Za-z0-9][A-Za-z0-9._-]*)==([^\s;\\]+)\s*(?:;\s*(.*?))?\s*\\?\s*$', line)
    if found and (not found.group(3) or applies(found.group(3))):
        want[norm(found.group(1))] = found.group(2)
have = {norm(d.metadata['Name']): d.version for d in m.distributions()}
differ = [(k, want[k], have.get(k)) for k in sorted(want) if have.get(k) != want[k]]
print(len(want), 'pins,', len(differ), 'not installed at the locked version', differ[:6] if differ else '')
raise SystemExit(1 if differ else 0)
PYEOF
}
guard_json() {      # guard_json OUT: the plugin's maintenance guard, run on its own, the way the plugin runs it
  in_world "$TOOL/bin/python" -I -B "$PI/plugins/pi-omnigent-plugin/src/maintenance_preservation.py" --omnigent-bin "$LAUNCHER" --state-dir "$STATE" > "$1" 2>"$1.err"
}
stray_omnigent() {  # old-version dist-info of the omnigent family anywhere in the state, except uv's cache (which keeps what it unpacked) and the copy the plugin keeps as the way back
  find "$STATE" \( -path "$STATE/uv-cache" -o -path "$STATE/uv/tools/omnigent.previous" \) -prune -o -name "omnigent*-$OLD_OMNIGENT.dist-info" -print 2>/dev/null
}
tools_with_kept() { printf '%somnigent.previous ' "$1"; }   # tools_with_kept NAMES: the listing of uv/tools after a replacement that was accepted: the environment and the old copy kept beside it

install_dependencies() {  # install_dependencies PI TAG [--update] [NAME=VALUE ...]: foreground, logs <TAG>.json/.err, sets RC
  local pi="$1" tag="$2" flag="" ; shift 2
  if [ "${1:-}" = --update ]; then flag=--update; shift; fi
  run_in "$pi" "$@" -- timeout --kill-after=15 "$TIMEOUT_SECONDS" "$pi/bin/pi-omnigent" install-dependencies $flag > "$LOGS/$tag.json" 2> "$LOGS/$tag.err"
  RC=$?
}

build_old_world() {  # build_old_world PI: the plugin of v0.2.18 installs its Omnigent 0.16.0
  local pi="$1" extra=() started=$SECONDS
  say "  building the old world (plugin $OLD_PLUGIN_VERSION installs Omnigent $OLD_OMNIGENT, $OLD_RESOLUTION) ..."
  make_old_world "$pi"
  set_paths "$pi"
  if [ "$OLD_RESOLUTION" = locked ]; then extra=("UV_CONSTRAINT=$pi/omnigent/requirements.lock"); fi
  install_dependencies "$pi" "$SC-old-install" ${extra[@]+"${extra[@]}"}
  local problem=""
  [ "$RC" = 0 ] || problem="exit status $RC"
  [ "$(jfield "$LOGS/$SC-old-install.json" ok)" = true ] || problem="${problem:+$problem; }ok is not true"
  [ "$(tool_version)" = "$OLD_OMNIGENT" ] || problem="${problem:+$problem; }the tool environment has omnigent '$(tool_version)'"
  case "$(launcher_version)" in *"$OLD_OMNIGENT"*) ;; *) problem="${problem:+$problem; }the launcher does not report $OLD_OMNIGENT" ;; esac
  if [ "$OLD_RESOLUTION" = locked ] && ! pins_differ "$pi/omnigent/requirements.lock" > "$LOGS/$SC-old-pins.txt" 2>&1; then
    problem="${problem:+$problem; }the old environment is not the old lock ($(cat "$LOGS/$SC-old-pins.txt"))"
  fi
  if [ -n "$problem" ]; then
    tail_of "$LOGS/$SC-old-install.json" 20; tail_of "$LOGS/$SC-old-install.err" 10
    die "the old world could not be built: $problem (logs $LOGS/$SC-old-install.*)"
  fi
  say "  old world ready in $((SECONDS - started)) s: omnigent $(tool_version), $(du -sm "$pi" 2>/dev/null | cut -f1) MiB, $(free_mb) MiB free"
}

start_index() {     # start_index NAME [OPTIONS ...]: sets INDEX_URL, INDEX_LOG, INDEX_PID
  local name="$1" ready="$WORK/tmp/$1.ready"; shift
  rm -f "$ready"
  INDEX_LOG="$LOGS/$name.index.jsonl"
  setsid python3 -I -B "$REPO/tests/upgrade_rehearsal_index.py" --log "$INDEX_LOG" --ready "$ready" "$@" > "$LOGS/$name.index.out" 2>&1 &
  INDEX_PID=$!; PIDS+=("$INDEX_PID")
  local waited=0
  while [ ! -s "$ready" ] && [ "$waited" -lt 100 ]; do sleep 0.2; waited=$((waited + 1)); done
  [ -s "$ready" ] || { tail_of "$LOGS/$name.index.out"; die "the index server did not start"; }
  INDEX_URL="http://127.0.0.1:$(cat "$ready")/simple/"
}
stop_index() { kill -TERM -- "-$INDEX_PID" 2>/dev/null; wait "$INDEX_PID" 2>/dev/null; }
point_uv_at() {     # point_uv_at PI URL: the user-level uv.toml of the world's HOME (the plugin's uv reads it)
  mkdir -p "$1/home/.config/uv"
  printf '[[index]]\nurl = "%s"\ndefault = true\n' "$2" > "$1/home/.config/uv/uv.toml"
}
unpoint_uv() { rm -f "$1/home/.config/uv/uv.toml"; }

begin_scenario() {  # begin_scenario LETTER TITLE
  SC="$1"; SC_PASS=0; SC_FAIL=0
  local free; free="$(free_mb)"
  [ "$free" -ge "$MIN_FREE_MB" ] || die "only $free MiB free below $WORK; scenario $SC needs about 1.5 GB and does not start below $MIN_FREE_MB MiB (UPGRADE_MIN_FREE_MB)"
  say ""
  say "== scenario $SC: $2"
  PI="$WORK/$SC/pi-agent"
  mkdir -p "$PI"
}
end_scenario() {
  [ "$KEEP" = 1 ] || remove_tree "$WORK/$SC"
  RESULT[$SC]="$SC_PASS passed, $SC_FAIL failed"
  [ "$SC_FAIL" = 0 ] && SC_OK[$SC]=1 || SC_OK[$SC]=0
}

declare -A RESULT SC_OK
without_restore() {   # the plugin that lib/pins.sh pins is known to lack the restore when its version is listed; an archive given by hand never is assumed to
  [ "$CANDIDATE" = 1 ] && return 1
  case " $WITHOUT_RESTORE " in *" $NEW_PLUGIN_VERSION "*) return 0 ;; esac
  return 1
}

# ---- scenario A ----------------------------------------------------------------------------------------------------------------
scenario_a() {
  begin_scenario A "clean replacement, Omnigent $OLD_OMNIGENT -> $NEW_OMNIGENT, plugin $NEW_PLUGIN_VERSION (expected to pass)"
  build_old_world "$PI"
  manifest "$TOOL" "$LOGS/A-old-tool.manifest" >/dev/null
  local tools_before bin_before
  tools_before="$(names_in "$STATE/uv/tools")"; bin_before="$(names_in "$STATE/bin")"
  say "  replacing: the kit of this checkout and its plugin $NEW_PLUGIN_VERSION, then pi-omnigent install-dependencies --update ..."
  upgrade_kit "$PI"
  local started=$SECONDS
  install_dependencies "$PI" A-upgrade --update
  say "  the command ended with status $RC after $((SECONDS - started)) s, $(free_mb) MiB free"
  local json="$LOGS/A-upgrade.json"

  expect_equal "exit status" "$RC" 0
  expect_equal "ok" "$(jfield "$json" ok)" true
  expect_equal "no issues" "$(jfield "$json" issues)" '[]'
  expect_equal "changed" "$(jfield "$json" changed)" true
  expect_equal "installed" "$(jfield "$json" installed)" '["omnigent"]'
  expect_equal "upgrade.state" "$(jfield "$json" upgrade.state)" applied
  expect_equal "upgrade.from" "$(jfield "$json" upgrade.from)" "$OLD_OMNIGENT"
  expect_equal "upgrade.to" "$(jfield "$json" upgrade.to)" "$NEW_OMNIGENT"
  expect_equal "maintenance guard ok (plugin's own run)" "$(jfield "$json" maintenancePreservation.ok)" true
  expect_equal "maintenance guard core version" "$(jfield "$json" maintenancePreservation.coreVersion)" "$NEW_OMNIGENT"
  case "$(jfield "$json" maintenancePreservation.state)" in applied|verified) pass "maintenance guard state ($(jfield "$json" maintenancePreservation.state))" ;; *) fail "maintenance guard state is '$(jfield "$json" maintenancePreservation.state)'" ;; esac

  expect_equal "omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  case "$(launcher_version)" in *"$NEW_OMNIGENT"*) pass "the launcher reports $NEW_OMNIGENT" ;; *) fail "the launcher reports: $(launcher_version | head -2)" ;; esac
  if pins_differ "$PI/omnigent/requirements.lock" > "$LOGS/A-pins.txt" 2>&1; then pass "every pin of the lock is installed ($(cat "$LOGS/A-pins.txt"))"; else fail "pins: $(cat "$LOGS/A-pins.txt")"; fi
  check "omnigent, psutil, httpx and yaml import" in_world "$TOOL/bin/python" -I -B -c 'import omnigent, psutil, httpx, yaml'
  if guard_json "$LOGS/A-guard.json"; then
    expect_equal "the guard, run again on its own: ok" "$(jfield "$LOGS/A-guard.json" ok)" true
    expect_equal "the guard, run again on its own: state" "$(jfield "$LOGS/A-guard.json" state)" verified
  else fail "the guard, run again on its own, refused: $(head -c 300 "$LOGS/A-guard.json" 2>/dev/null) $(head -c 300 "$LOGS/A-guard.json.err" 2>/dev/null)"; fi
  if [ -f "$PI/bin/omnigent-apply-patches.py" ]; then
    in_world "$TOOL/bin/python" -I -B "$PI/bin/omnigent-apply-patches.py" --tool-dir "$TOOL" --check --running-host ignore > "$LOGS/A-patches.txt" 2>&1
    if grep -q 'needs the patch' "$LOGS/A-patches.txt"; then fail "the kit's patches are not all in place: $(grep 'needs the patch' "$LOGS/A-patches.txt" | head -3 | tr '\n' ';')"
    else pass "the kit's patches are in place (--check finds none outstanding)"; fi
  fi
  expect_equal "no omnigent $OLD_OMNIGENT dist-info outside uv's cache" "$(stray_omnigent | tr '\n' ' ')" ""
  expect_equal "launcher points into the tool environment" "$(readlink "$LAUNCHER" 2>/dev/null | sed "s#^$TOOL/##")" "bin/omnigent"
  expect_equal "beside the environment under uv/tools: the old copy, kept, and nothing else" "$(names_in "$STATE/uv/tools")" "$(tools_with_kept "$tools_before")"
  expect_equal "nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/A-kept.manifest" >/dev/null
  if cmp -s "$LOGS/A-old-tool.manifest" "$LOGS/A-kept.manifest"; then pass "the kept copy is the old environment, file for file ($(wc -l < "$LOGS/A-old-tool.manifest") entries)"
  else fail "the kept copy is not the old environment: $(wc -l < "$LOGS/A-kept.manifest") entries, $(wc -l < "$LOGS/A-old-tool.manifest") before; $(diff "$LOGS/A-old-tool.manifest" "$LOGS/A-kept.manifest" | grep -c '^<') of them gone or changed"; fi
  expect_equal "replace/previous.json: the version it keeps" "$(jfield "$STATE/replace/previous.json" from)" "$OLD_OMNIGENT"
  expect_equal "replace/previous.json: the version that replaced it" "$(jfield "$STATE/replace/previous.json" to)" "$NEW_OMNIGENT"
  if [ -e "$STATE/uv/tools/omnigent.aside" ] || [ -e "$STATE/replace/journal.json" ]; then fail "an aside copy or a journal is left"; else pass "no aside copy and no journal are left"; fi
  in_world "$PI/bin/pi-omnigent" status > "$LOGS/A-status.json" 2> "$LOGS/A-status.err"
  expect_equal "pi-omnigent status: previousOmnigent.version" "$(jfield "$LOGS/A-status.json" previousOmnigent.version)" "$OLD_OMNIGENT"
  expect_equal "pi-omnigent status: previousOmnigent.replacedBy" "$(jfield "$LOGS/A-status.json" previousOmnigent.replacedBy)" "$NEW_OMNIGENT"
  expect_equal "pi-omnigent status: previousOmnigent.command" "$(jfield "$LOGS/A-status.json" previousOmnigent.command)" "pi-omnigent repair --rollback"

  install_dependencies "$PI" A-again
  expect_equal "a second install-dependencies: exit status" "$RC" 0
  expect_equal "a second install-dependencies: changed" "$(jfield "$LOGS/A-again.json" changed)" false
  case "$(jfield "$LOGS/A-again.json" upgrade)" in null|'<missing>') pass "a second install-dependencies: no upgrade reported" ;; *) fail "a second install-dependencies reports an upgrade: $(jfield "$LOGS/A-again.json" upgrade)" ;; esac
  expect_equal "a second install-dependencies: guard" "$(jfield "$LOGS/A-again.json" maintenancePreservation.ok)" true
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/A-kept-again.manifest" >/dev/null
  if cmp -s "$LOGS/A-old-tool.manifest" "$LOGS/A-kept-again.manifest"; then pass "a second install-dependencies: the kept copy is still there, as it was"; else fail "a second install-dependencies changed or lost the kept copy"; fi
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 40; tail_of "$LOGS/A-upgrade.err" 10; fi
  end_scenario
}

# ---- scenario B ----------------------------------------------------------------------------------------------------------------
scenario_b() {
  begin_scenario B "the download fails after the resolution, plugin $NEW_PLUGIN_VERSION"
  if without_restore; then
    say "  EXPECTED TO FAIL: plugin $NEW_PLUGIN_VERSION replaces with 'uv tool install --force', which removes the working environment before it"
    say "  downloads anything (review upgrade-path F1). It passes only with the plugin that warms the cache, installs offline and restores."
  else
    say "  plugin $NEW_PLUGIN_VERSION is not in UPGRADE_PLUGINS_WITHOUT_RESTORE: it is expected to keep the old environment when the download fails"
  fi
  build_old_world "$PI"
  manifest "$TOOL" "$LOGS/B-old-tool.manifest" >/dev/null
  local tools_before bin_before launcher_before
  tools_before="$(names_in "$STATE/uv/tools")"; bin_before="$(names_in "$STATE/bin")"; launcher_before="$(readlink "$LAUNCHER")"
  upgrade_kit "$PI"

  start_index B-fail --fail-file "omnigent-$NEW_OMNIGENT-*.whl" --fail-status 404 --stall "$STALL_SECONDS"
  point_uv_at "$PI" "$INDEX_URL"
  say "  index $INDEX_URL: pages and metadata served, the wheel of omnigent $NEW_OMNIGENT refused with 404 after ${STALL_SECONDS} s"
  say "  pi-omnigent install-dependencies --update ..."
  local started=$SECONDS
  world_env "$PI"
  setsid env "${WENV[@]}" "UV_DEFAULT_INDEX=$INDEX_URL" timeout --kill-after=15 "$TIMEOUT_SECONDS" "$PI/bin/pi-omnigent" install-dependencies --update \
    > "$LOGS/B-upgrade.json" 2> "$LOGS/B-upgrade.err" &
  local command_pid=$!; PIDS+=("$command_pid")
  local json="$LOGS/B-upgrade.json" reached=0
  while kill -0 "$command_pid" 2>/dev/null; do
    if grep -q '"event": "stall"' "$INDEX_LOG" 2>/dev/null; then reached=1; break; fi
    sleep 0.2
  done
  if [ "$reached" = 0 ]; then
    wait "$command_pid" 2>/dev/null
    tail_of "$json" 20; tail_of "$LOGS/B-upgrade.err" 10
    stop_index
    die "scenario B: the command ended without ever asking the index for the wheel of omnigent $NEW_OMNIGENT; the failure could not be injected (does the plugin use another index, or have the packages already?)"
  fi
  say "  the download of omnigent $NEW_OMNIGENT is in flight (held back by the index) after $((SECONDS - started)) s; the old environment, now:"
  if [ -d "$TOOL" ]; then
    manifest "$TOOL" "$WORK/tmp/during.manifest" >/dev/null
    if cmp -s "$WORK/tmp/during.manifest" "$LOGS/B-old-tool.manifest"; then say "    the tool directory is there, file for file as it was"
    else say "    the tool directory is there and is NOT as it was ($(wc -l < "$WORK/tmp/during.manifest") entries, $(wc -l < "$LOGS/B-old-tool.manifest") before)"; fi
  else say "    the tool directory is gone"; fi
  expect_equal "during the download: the tool environment still reports omnigent" "$(tool_version)" "$OLD_OMNIGENT"
  expect_equal "during the download: the launcher still points where it did" "$(readlink "$LAUNCHER" 2>/dev/null)" "$launcher_before"
  wait "$command_pid" 2>/dev/null
  local rc=$?
  say "  the command ended with status $rc after $((SECONDS - started)) s"
  stop_index
  unpoint_uv "$PI"
  local failed_requests; failed_requests="$(grep -c '"failed": true' "$INDEX_LOG" 2>/dev/null)"
  [ "${failed_requests:-0}" -ge 1 ] && pass "the index refused the wheel ($failed_requests request(s))" || fail "the index never refused the wheel"

  [ "$rc" != 0 ] && pass "the command failed (status $rc)" || fail "the command did not fail (status 0)"
  expect_equal "ok" "$(jfield "$json" ok)" false
  [ "$(jfield "$json" issues)" != '[]' ] && [ "$(jfield "$json" issues)" != '<missing>' ] && pass "an issue is reported" || fail "no issue is reported"
  local text; text="$(report_text "$json" "$LOGS/B-upgrade.err")"
  say "  what the command says: $(printf '%s' "$text" | tr '\n' '|' | head -c 400)"
  if printf '%s' "$text" | grep -Eiq -- "$REASON_PATTERN"; then pass "the output says why (matches '$REASON_PATTERN')"
  else fail "the output does not say why it failed (no match for '$REASON_PATTERN'): $(jfield "$json" issues | head -c 300)"; fi
  if printf '%s' "$text" | grep -Eiq -- "$KEPT_PATTERN"; then pass "the output says that the old Omnigent was kept (matches '$KEPT_PATTERN')"
  else fail "the output does not say that the old Omnigent was kept (no match for '$KEPT_PATTERN')"; fi

  manifest "$TOOL" "$LOGS/B-after-failure.manifest" >/dev/null
  if cmp -s "$LOGS/B-old-tool.manifest" "$LOGS/B-after-failure.manifest"; then pass "after the failure the tool environment is the old one, file for file ($(wc -l < "$LOGS/B-old-tool.manifest") entries)"
  else
    fail "after the failure the tool environment is not the old one: $(wc -l < "$LOGS/B-after-failure.manifest") entries now, $(wc -l < "$LOGS/B-old-tool.manifest") before; $(diff "$LOGS/B-old-tool.manifest" "$LOGS/B-after-failure.manifest" | grep -c '^<') of them gone or changed"
  fi
  expect_equal "after the failure: omnigent of the tool environment" "$(tool_version)" "$OLD_OMNIGENT"
  case "$(launcher_version)" in *"$OLD_OMNIGENT"*) pass "after the failure: the launcher reports $OLD_OMNIGENT" ;; *) fail "after the failure: the launcher reports: $(launcher_version | head -2 | tr '\n' ' ')" ;; esac
  check "after the failure: omnigent, psutil, httpx and yaml import" in_world "$TOOL/bin/python" -I -B -c 'import omnigent, psutil, httpx, yaml'
  expect_equal "after the failure: nothing beside the environment under uv/tools" "$(names_in "$STATE/uv/tools")" "$tools_before"
  expect_equal "after the failure: nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"

  say "  retry with a healthy index (direct):"
  install_dependencies "$PI" B-retry --update
  expect_equal "retry: exit status" "$RC" 0
  expect_equal "retry: ok" "$(jfield "$LOGS/B-retry.json" ok)" true
  expect_equal "retry: omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  expect_equal "retry: maintenance guard" "$(jfield "$LOGS/B-retry.json" maintenancePreservation.ok)" true
  expect_equal "retry: no omnigent $OLD_OMNIGENT dist-info outside uv's cache and the kept copy" "$(stray_omnigent | tr '\n' ' ')" ""
  expect_equal "retry: beside the environment under uv/tools: the old copy, kept, and nothing else" "$(names_in "$STATE/uv/tools")" "$(tools_with_kept "$tools_before")"
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/B-kept.manifest" >/dev/null
  if cmp -s "$LOGS/B-old-tool.manifest" "$LOGS/B-kept.manifest"; then pass "retry: the kept copy is the old environment, file for file ($(wc -l < "$LOGS/B-old-tool.manifest") entries)"
  else fail "retry: the kept copy is not the old environment ($(wc -l < "$LOGS/B-kept.manifest") entries, $(wc -l < "$LOGS/B-old-tool.manifest") before)"; fi
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 30; tail_of "$LOGS/B-upgrade.err" 10; fi
  end_scenario
}

# ---- helpers of the scenarios beyond A and B ----------------------------------------------------------------------------------------
tools_before=""; bin_before=""; launcher_before=""     # set by prepare_world: what the old world has beside its environment
file_part() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '-'; }     # a label as a part of a file name
proc_state() {   # proc_state PID: the one-letter state in /proc/PID/stat (Z = killed and not yet collected by its parent), or gone
  if [ -r "/proc/$1/stat" ]; then sed -E 's/^.*\) (.) .*$/\1/' "/proc/$1/stat" 2>/dev/null || echo gone; else echo gone; fi
}
live_in_group() {   # live_in_group PGID: the pids of that process group that are not zombies, on one line
  local p out=""
  for p in $(pgrep -g "$1" 2>/dev/null); do [ "$(proc_state "$p")" = Z ] || out="$out$p "; done
  printf '%s' "$out"
}
group_after() {     # group_after PGID SECONDS: what is still alive in that group after at most that long (a zombie does not count)
  local i=0 max=$(($2 * 10))
  while [ -n "$(live_in_group "$1")" ] && [ "$i" -lt "$max" ]; do sleep 0.1; i=$((i + 1)); done
  live_in_group "$1"
}
step_status() {  # step_status JSON DEPENDENCY ACTION: the status of the first step of the report with that dependency and action, or <none>
  python3 -I -B - "$1" "$2" "$3" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception:
    print('<none>'); raise SystemExit
for step in value.get('steps') or []:
    if isinstance(step, dict) and step.get('dependency') == sys.argv[2] and step.get('action') == sys.argv[3]:
        print(step.get('status')); raise SystemExit
print('<none>')
PYEOF
}
steps_text() {   # steps_text JSON: the steps of a report on one line
  python3 -I -B - "$1" <<'PYEOF'
import json, sys
try:
    value = json.load(open(sys.argv[1], encoding='utf-8'))
except Exception:
    print('<no json>'); raise SystemExit
print('; '.join('%s %s %s' % (s.get('dependency'), s.get('action'), s.get('status')) for s in value.get('steps') or [] if isinstance(s, dict)) or '<no steps>')
PYEOF
}
dead_port() { python3 -I -B -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'; }

prepare_world() {   # the old world, a picture of its state, then the new kit and plugin on top (what the installer does)
  build_old_world "$PI"
  manifest "$TOOL" "$LOGS/$SC-old-tool.manifest" >/dev/null
  tools_before="$(names_in "$STATE/uv/tools")"; bin_before="$(names_in "$STATE/bin")"; launcher_before="$(readlink "$LAUNCHER")"
  upgrade_kit "$PI"
}
assert_old_intact() {   # assert_old_intact LABEL: the tool environment is the old one, file for file, and works; nothing beside it
  local label="$1" part; part="$(file_part "$1")"
  manifest "$TOOL" "$LOGS/$SC-$part.manifest" >/dev/null
  if cmp -s "$LOGS/$SC-old-tool.manifest" "$LOGS/$SC-$part.manifest"; then pass "$label: the tool environment is the old one, file for file ($(wc -l < "$LOGS/$SC-old-tool.manifest") entries)"
  else fail "$label: the tool environment is not the old one: $(wc -l < "$LOGS/$SC-$part.manifest") entries now, $(wc -l < "$LOGS/$SC-old-tool.manifest") before; $(diff "$LOGS/$SC-old-tool.manifest" "$LOGS/$SC-$part.manifest" | grep -c '^<') gone or changed"; fi
  expect_equal "$label: omnigent of the tool environment" "$(tool_version)" "$OLD_OMNIGENT"
  case "$(launcher_version)" in *"$OLD_OMNIGENT"*) pass "$label: the launcher reports $OLD_OMNIGENT" ;; *) fail "$label: the launcher reports: $(launcher_version | head -2 | tr '\n' ' ')" ;; esac
  check "$label: omnigent, psutil, httpx and yaml import" in_world "$TOOL/bin/python" -I -B -c 'import omnigent, psutil, httpx, yaml'
  expect_equal "$label: nothing beside the environment under uv/tools" "$(names_in "$STATE/uv/tools")" "$tools_before"
  expect_equal "$label: nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"
}
assert_new_done() {     # assert_new_done LABEL: the host ends on the new Omnigent, complete and guarded; the old environment is kept beside it, file for file; nothing else is left
  local label="$1" part; part="$(file_part "$1")"
  expect_equal "$label: omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  case "$(launcher_version)" in *"$NEW_OMNIGENT"*) pass "$label: the launcher reports $NEW_OMNIGENT" ;; *) fail "$label: the launcher reports: $(launcher_version | head -2 | tr '\n' ' ')" ;; esac
  if pins_differ "$PI/omnigent/requirements.lock" > "$LOGS/$SC-$part.pins.txt" 2>&1; then pass "$label: every pin of the lock is installed ($(cat "$LOGS/$SC-$part.pins.txt"))"; else fail "$label: pins: $(cat "$LOGS/$SC-$part.pins.txt")"; fi
  if guard_json "$LOGS/$SC-$part.guard.json"; then expect_equal "$label: the maintenance guard, run on its own: state" "$(jfield "$LOGS/$SC-$part.guard.json" state)" verified
  else fail "$label: the maintenance guard refused: $(head -c 300 "$LOGS/$SC-$part.guard.json" 2>/dev/null) $(head -c 300 "$LOGS/$SC-$part.guard.json.err" 2>/dev/null)"; fi
  expect_equal "$label: no omnigent $OLD_OMNIGENT dist-info outside uv's cache and the kept copy" "$(stray_omnigent | tr '\n' ' ')" ""
  expect_equal "$label: beside the environment under uv/tools: the old copy, kept, and nothing else" "$(names_in "$STATE/uv/tools")" "$(tools_with_kept "$tools_before")"
  expect_equal "$label: nothing new in bin" "$(names_in "$STATE/bin")" "$bin_before"
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/$SC-$part.kept.manifest" >/dev/null
  if cmp -s "$LOGS/$SC-old-tool.manifest" "$LOGS/$SC-$part.kept.manifest"; then pass "$label: the kept copy is the old environment, file for file ($(wc -l < "$LOGS/$SC-old-tool.manifest") entries)"
  else fail "$label: the kept copy is not the old environment: $(wc -l < "$LOGS/$SC-$part.kept.manifest") entries, $(wc -l < "$LOGS/$SC-old-tool.manifest") before"; fi
}
which_state() {         # old, new or broken: what the host has now
  local v; v="$(tool_version)"
  if [ "$v" = "$OLD_OMNIGENT" ]; then
    manifest "$TOOL" "$WORK/tmp/which.manifest" >/dev/null
    if cmp -s "$LOGS/$SC-old-tool.manifest" "$WORK/tmp/which.manifest"; then echo old; else echo broken; fi
  elif [ "$v" = "$NEW_OMNIGENT" ] && guard_json "$WORK/tmp/which.guard.json" && [ "$(jfield "$WORK/tmp/which.guard.json" state)" = verified ]; then echo new
  else echo broken; fi
}
wait_for() {            # wait_for SECONDS PID CONDITION...: until the condition holds (0), the process ends (1) or the time is up (2); polls every 20 ms
  local limit="$1" pid="$2" i=0; shift 2
  local max=$((limit * 50))
  while [ "$i" -lt "$max" ]; do
    if "$@"; then return 0; fi
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 0.02; i=$((i + 1))
  done
  return 2
}
background_update() {   # background_update TAG [NAME=VALUE ...]: pi-omnigent install-dependencies --update in a process group of its own; sets BG_PID
  local tag="$1"; shift
  world_env "$PI"
  setsid env "${WENV[@]}" "$@" timeout --kill-after=15 "$TIMEOUT_SECONDS" "$PI/bin/pi-omnigent" install-dependencies --update > "$LOGS/$tag.json" 2> "$LOGS/$tag.err" &
  BG_PID=$!; PIDS+=("$BG_PID")
}
retry_to_new() {        # retry_to_new TAG: an explicit update from where the failure left the host (on the old Omnigent) must end on the new one
  install_dependencies "$PI" "$1" --update
  expect_equal "$1: exit status" "$RC" 0
  expect_equal "$1: ok" "$(jfield "$LOGS/$1.json" ok)" true
  expect_equal "$1: maintenance guard" "$(jfield "$LOGS/$1.json" maintenancePreservation.ok)" true
  assert_new_done "$1"
}
update_again() {        # update_again TAG: an explicit update of a host that is on the new Omnigent already must end whole; what the plugin then does with the kept copy is reported, not judged
  install_dependencies "$PI" "$1" --update
  expect_equal "$1: exit status" "$RC" 0
  expect_equal "$1: ok" "$(jfield "$LOGS/$1.json" ok)" true
  expect_equal "$1: maintenance guard" "$(jfield "$LOGS/$1.json" maintenancePreservation.ok)" true
  expect_equal "$1: omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  if guard_json "$LOGS/$1.guard.json"; then expect_equal "$1: the maintenance guard, run on its own: state" "$(jfield "$LOGS/$1.guard.json" state)" verified
  else fail "$1: the maintenance guard refused: $(head -c 300 "$LOGS/$1.guard.json" 2>/dev/null) $(head -c 300 "$LOGS/$1.guard.json.err" 2>/dev/null)"; fi
  local kept="none"
  if [ -d "$STATE/uv/tools/omnigent.previous" ]; then
    manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/$1.kept.manifest" >/dev/null
    if cmp -s "$LOGS/$SC-old-tool.manifest" "$LOGS/$1.kept.manifest"; then kept="the old environment ($OLD_OMNIGENT), file for file"
    else kept="not the old environment ($(wc -l < "$LOGS/$1.kept.manifest") entries; replace/previous.json says from $(jfield "$STATE/replace/previous.json" from) to $(jfield "$STATE/replace/previous.json" to))"; fi
  fi
  say "  OBSERVED after an explicit --update of a host that is on $NEW_OMNIGENT already: kept copy: $kept; steps: $(steps_text "$LOGS/$1.json")"
}

# ---- G1 ------------------------------------------------------------------------------------------------------------------------------
scenario_g1() {
  begin_scenario G1 "the network is cut (every proxy at a closed port) and the uv cache is cold, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  remove_tree "$STATE/uv-cache"
  local port proxy started=$SECONDS; port="$(dead_port)"; proxy="http://127.0.0.1:$port"
  say "  uv cache removed; HTTPS_PROXY, HTTP_PROXY and ALL_PROXY point at $proxy, where nothing listens; pi-omnigent install-dependencies --update ..."
  install_dependencies "$PI" G1-cut --update "HTTPS_PROXY=$proxy" "HTTP_PROXY=$proxy" "ALL_PROXY=$proxy" "https_proxy=$proxy" "http_proxy=$proxy" "all_proxy=$proxy"
  local took=$((SECONDS - started)) json="$LOGS/G1-cut.json"
  say "  the command ended with status $RC after $took s"
  [ "$RC" != 0 ] && pass "the command failed (status $RC)" || fail "the command did not fail (status 0)"
  [ "$took" -lt 240 ] && pass "it gave up in $took s (limit 240)" || fail "it took $took s to give up"
  expect_equal "ok" "$(jfield "$json" ok)" false
  local text; text="$(report_text "$json" "$LOGS/G1-cut.err")"
  say "  what the command says: $(printf '%s' "$text" | tr '\n' '|' | head -c 500)"
  if printf '%s' "$text" | grep -Eiq -- "$REASON_PATTERN"; then pass "the output says why (matches '$REASON_PATTERN')"; else fail "the output does not say why it failed (no match for '$REASON_PATTERN')"; fi
  if printf '%s' "$text" | grep -Eiq -- "$KEPT_PATTERN"; then pass "the output says that the old Omnigent was kept (matches '$KEPT_PATTERN')"; else fail "the output does not say that the old Omnigent was kept (no match for '$KEPT_PATTERN')"; fi
  say "  the attempt record: $(head -c 300 "$STATE/replace/attempt.json" 2>/dev/null)"
  assert_old_intact "after the cut"
  retry_to_new G1-retry
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 30; tail_of "$LOGS/G1-cut.err" 10; fi
  end_scenario
}

# ---- G2 ------------------------------------------------------------------------------------------------------------------------------
scenario_g2() {
  begin_scenario G2 "SIGKILL of the whole process group while the packages are downloading, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  start_index G2 --fail-file "omnigent-$NEW_OMNIGENT-*.whl" --fail-status 404 --stall 240
  point_uv_at "$PI" "$INDEX_URL"
  background_update G2-killed "UV_DEFAULT_INDEX=$INDEX_URL"
  local pid="$BG_PID" started=$SECONDS got
  wait_for 300 "$pid" grep -q '"event": "stall"' "$INDEX_LOG"; got=$?
  if [ "$got" != 0 ]; then
    kill -KILL -- "-$pid" 2>/dev/null; stop_index; unpoint_uv "$PI"; tail_of "$LOGS/G2-killed.json" 20; tail_of "$LOGS/G2-killed.err" 10
    die "scenario G2: the download of omnigent $NEW_OMNIGENT was never reached (wait_for returned $got)"
  fi
  say "  the download of omnigent $NEW_OMNIGENT is in flight after $((SECONDS - started)) s: SIGKILL to the whole process group $pid"
  kill -KILL -- "-$pid" 2>/dev/null
  wait "$pid" 2>/dev/null; local rc=$?
  stop_index; unpoint_uv "$PI"
  expect_equal "the command was killed (status 137)" "$rc" 137
  expect_equal "no process of the killed group is left (10 s allowed, zombies do not count)" "$(group_after "$pid" 10)" ""
  assert_old_intact "after the kill"
  say "  journal: $(head -c 200 "$STATE/replace/journal.json" 2>/dev/null); attempt: $(head -c 300 "$STATE/replace/attempt.json" 2>/dev/null)"
  install_dependencies "$PI" G2-next
  say "  the next plain run: status $RC, steps: $(steps_text "$LOGS/G2-next.json"); says: $(report_text "$LOGS/G2-next.json" "$LOGS/G2-next.err" | tr '\n' '|' | head -c 400)"
  expect_equal "the next plain run: exit status" "$RC" 0
  local kind; kind="$(which_state)"
  case "$kind" in
    old) pass "after the next plain run the host has a whole environment: the old one"
         expect_equal "the next plain run: nothing beside the environment under uv/tools" "$(names_in "$STATE/uv/tools")" "$tools_before"
         retry_to_new G2-update ;;
    new) pass "after the next plain run the host has a whole environment: the new one"
         assert_new_done "after the next plain run"
         update_again G2-update ;;
    *)   fail "after the next plain run the host has a broken environment" ;;
  esac
  if [ "$SC_FAIL" != 0 ]; then tail_of "$LOGS/G2-next.json" 30; tail_of "$LOGS/G2-next.err" 10; fi
  end_scenario
}

# ---- G3 ------------------------------------------------------------------------------------------------------------------------------
scenario_g3() {
  begin_scenario G3 "SIGKILL after uv has installed the new copy and before the old copy is dropped, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  background_update G3-killed
  local pid="$BG_PID" started=$SECONDS got
  wait_for 600 "$pid" test -e "$STATE/uv/tools/omnigent.aside" -a -e "$TOOL/uv-receipt.toml"; got=$?
  if [ "$got" != 0 ]; then
    kill -KILL -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null; tail_of "$LOGS/G3-killed.json" 20; tail_of "$LOGS/G3-killed.err" 10
    die "scenario G3: the window (old copy aside, new copy installed) was not seen (wait_for returned $got)"
  fi
  kill -KILL -- "-$pid" 2>/dev/null
  say "  the old copy is aside and uv has written the receipt of the new one, $((SECONDS - started)) s after the start: SIGKILL to the group $pid"
  wait "$pid" 2>/dev/null; local rc=$?
  expect_equal "the command was killed (status 137)" "$rc" 137
  say "  after the kill: aside copy $([ -e "$STATE/uv/tools/omnigent.aside" ] && echo present || echo absent), journal phase $(jfield "$STATE/replace/journal.json" phase), tool omnigent $(tool_version)"
  [ -e "$STATE/uv/tools/omnigent.aside" ] && pass "the old copy is still beside the tool directory after the kill" || fail "the old copy is not beside the tool directory: the window was missed"
  install_dependencies "$PI" G3-next
  say "  the next plain run: status $RC, steps: $(steps_text "$LOGS/G3-next.json"); says: $(report_text "$LOGS/G3-next.json" "$LOGS/G3-next.err" | tr '\n' '|' | head -c 400)"
  expect_equal "the next plain run: exit status" "$RC" 0
  expect_equal "the next plain run: the interrupted replacement is" "$(step_status "$LOGS/G3-next.json" omnigent recovery)" committed
  expect_equal "the next plain run: maintenance guard" "$(jfield "$LOGS/G3-next.json" maintenancePreservation.ok)" true
  assert_new_done "after the next plain run"
  install_dependencies "$PI" G3-again
  expect_equal "a further install-dependencies: exit status" "$RC" 0
  expect_equal "a further install-dependencies: changed" "$(jfield "$LOGS/G3-again.json" changed)" false
  if [ "$SC_FAIL" != 0 ]; then tail_of "$LOGS/G3-next.json" 30; tail_of "$LOGS/G3-next.err" 10; fi
  end_scenario
}

# ---- G4 ------------------------------------------------------------------------------------------------------------------------------
scenario_g4() {
  begin_scenario G4 "the index disappears when the old copy has been set aside, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  start_index G4
  point_uv_at "$PI" "$INDEX_URL"
  background_update G4-upgrade "UV_DEFAULT_INDEX=$INDEX_URL"
  local pid="$BG_PID" started=$SECONDS got
  wait_for 600 "$pid" test -e "$STATE/uv/tools/omnigent.aside"; got=$?
  if [ "$got" != 0 ]; then
    kill -KILL -- "-$pid" 2>/dev/null; stop_index; unpoint_uv "$PI"; wait "$pid" 2>/dev/null; tail_of "$LOGS/G4-upgrade.json" 20; tail_of "$LOGS/G4-upgrade.err" 10
    die "scenario G4: the old copy was never set aside (wait_for returned $got)"
  fi
  local requests; requests="$(wc -l < "$INDEX_LOG")"
  stop_index
  say "  the old copy was set aside $((SECONDS - started)) s after the start; the index ($requests logged requests) was stopped at that moment, nothing listens any more"
  wait "$pid" 2>/dev/null; local rc=$?
  unpoint_uv "$PI"
  say "  the command ended with status $rc after $((SECONDS - started)) s; steps: $(steps_text "$LOGS/G4-upgrade.json")"
  expect_equal "exit status" "$rc" 0
  expect_equal "ok" "$(jfield "$LOGS/G4-upgrade.json" ok)" true
  expect_equal "upgrade.state" "$(jfield "$LOGS/G4-upgrade.json" upgrade.state)" applied
  expect_equal "upgrade.from" "$(jfield "$LOGS/G4-upgrade.json" upgrade.from)" "$OLD_OMNIGENT"
  expect_equal "upgrade.to" "$(jfield "$LOGS/G4-upgrade.json" upgrade.to)" "$NEW_OMNIGENT"
  expect_equal "maintenance guard" "$(jfield "$LOGS/G4-upgrade.json" maintenancePreservation.ok)" true
  assert_new_done "after the update"
  if [ "$SC_FAIL" != 0 ]; then tail_of "$LOGS/G4-upgrade.json" 30; tail_of "$LOGS/G4-upgrade.err" 10; fi
  end_scenario
}

# ---- K -------------------------------------------------------------------------------------------------------------------------------
scenario_k() {
  local mode="$K_EXPECT"
  begin_scenario K "SIGKILL after the old copy was set aside; the parent does not collect the killed command for $K_HOLD s (expect: $mode), plugin $NEW_PLUGIN_VERSION"
  prepare_world
  local status="$LOGS/K-helper.status"; rm -f "$status"
  world_env "$PI"
  setsid python3 -I -B "$ZOMBIE_PARENT" --watch "$STATE/uv/tools/omnigent.aside" --delay "$K_DELAY" --hold "$K_HOLD" --status "$status" \
    --out "$LOGS/K-killed.json" --err "$LOGS/K-killed.err" -- env "${WENV[@]}" PYTHONDONTWRITEBYTECODE=1 "$PI/bin/pi-omnigent" install-dependencies --update \
    > "$LOGS/K-helper.out" 2>&1 &
  local helper=$! started=$SECONDS got; PIDS+=("$helper")
  wait_for 600 "$helper" grep -qs killed_after_watch_s "$status"; got=$?
  if [ "$got" != 0 ]; then
    kill -KILL -- "-$helper" 2>/dev/null; tail_of "$status" 5; tail_of "$LOGS/K-helper.out" 10; tail_of "$LOGS/K-killed.err" 10
    die "scenario K: the helper never killed the command (wait_for returned $got)"
  fi
  local zpid; zpid="$(python3 -I -B -c 'import json,sys; print(json.loads(open(sys.argv[1]).readline())["pid"])' "$status")"
  say "  SIGKILL sent to the group of the command (pid $zpid) $K_DELAY s after the old copy was set aside, $((SECONDS - started)) s after the start; $(head -1 "$status")"
  say "  the lock owner's state now: $(proc_state "$zpid") (Z = killed, not collected by its parent); aside copy $([ -e "$STATE/uv/tools/omnigent.aside" ] && echo present || echo absent), journal phase $(jfield "$STATE/replace/journal.json" phase)"
  expect_equal "the killed command is a zombie (state Z) when the first plain run starts" "$(proc_state "$zpid")" Z
  local t0=$SECONDS first_rc first_code first_took
  install_dependencies "$PI" K-first
  first_rc="$RC"; first_took=$((SECONDS - t0)); first_code="$(jfield "$LOGS/K-first.json" error.code)"
  say "  the first plain run: status $first_rc after $first_took s; error.code $first_code; steps: $(steps_text "$LOGS/K-first.json"); says: $(report_text "$LOGS/K-first.json" "$LOGS/K-first.err" | tr '\n' '|' | head -c 500)"
  expect_equal "the killed command was still a zombie when the first plain run ended" "$(proc_state "$zpid")" Z
  if [ "$mode" = free ]; then
    [ "$first_code" != OPERATION_BUSY ] && pass "the first plain run did not answer OPERATION_BUSY (error.code $first_code)" || fail "the first plain run answered OPERATION_BUSY although its owner was only a zombie"
    expect_equal "the first plain run: exit status" "$first_rc" 0
    expect_equal "the first plain run: the interrupted replacement is" "$(step_status "$LOGS/K-first.json" omnigent recovery)" restored
    case "$(which_state)" in
      old) pass "after the first plain run the host has the old environment (the plugin holds the next try back)"; assert_old_intact "after the first plain run" ;;
      new) pass "after the first plain run the host has the new environment (the plugin tries again at once)"; assert_new_done "after the first plain run" ;;
      *)   fail "after the first plain run the host has a broken environment" ;;
    esac
  else
    expect_equal "control (a plugin that does not free the lock of a killed command): the first plain run answers" "$first_code" OPERATION_BUSY
    expect_equal "control: the old copy is still aside while it answers busy" "$([ -e "$STATE/uv/tools/omnigent.aside" ] && echo present || echo absent)" present
  fi
  # the zombie goes away when its parent (the helper) ends: wait for that, then everything must work in both modes
  local waited=0
  while [ "$(proc_state "$zpid")" != gone ] && [ "$waited" -lt $((K_HOLD * 10 + 300)) ]; do sleep 0.1; waited=$((waited + 1)); done
  expect_equal "the zombie was collected when its parent ended" "$(proc_state "$zpid")" gone
  install_dependencies "$PI" K-second
  say "  a plain run after the zombie is gone: status $RC, steps: $(steps_text "$LOGS/K-second.json"); says: $(report_text "$LOGS/K-second.json" "$LOGS/K-second.err" | tr '\n' '|' | head -c 400)"
  expect_equal "a plain run after the zombie is gone: exit status" "$RC" 0
  expect_equal "a plain run after the zombie is gone: error.code is not OPERATION_BUSY" "$([ "$(jfield "$LOGS/K-second.json" error.code)" = OPERATION_BUSY ] && echo busy || echo free)" free
  if [ "$mode" = busy ]; then expect_equal "control: the interrupted replacement is undone by the run after" "$(step_status "$LOGS/K-second.json" omnigent recovery)" restored; fi
  case "$(which_state)" in
    old) pass "after the second plain run the host has the old environment"; assert_old_intact "after the second plain run"; retry_to_new K-update ;;
    new) pass "after the second plain run the host has the new environment"; assert_new_done "after the second plain run"; update_again K-update ;;
    *)   fail "after the second plain run the host has a broken environment" ;;
  esac
  if [ "$SC_FAIL" != 0 ]; then tail_of "$LOGS/K-first.json" 30; tail_of "$LOGS/K-first.err" 10; fi
  end_scenario
}

# ---- helpers of R1 to R3 ----------------------------------------------------------------------------------------------------------
light_manifest() {  # light_manifest DIR OUTFILE: every file below DIR with mode and size (no hash: the files are only ever renamed), every link with its target
  python3 -I -B - "$1" "$2" <<'PYEOF'
import os, stat, sys
root, out = sys.argv[1], sys.argv[2]
rows = []
for base, dirs, files in os.walk(root):
    dirs[:] = sorted(d for d in dirs if d != '__pycache__')
    for name in sorted(dirs + files):
        path = os.path.join(base, name)
        info = os.lstat(path)
        rel = os.path.relpath(path, root)
        if stat.S_ISLNK(info.st_mode):
            rows.append('%s\tlink\t%s' % (rel, os.readlink(path)))
        elif stat.S_ISDIR(info.st_mode):
            rows.append('%s\tdir' % rel)
        elif stat.S_ISREG(info.st_mode):
            rows.append('%s\tfile\t%o\t%d' % (rel, info.st_mode & 0o7777, info.st_size))
        else:
            rows.append('%s\tother\t%o' % (rel, info.st_mode))
rows.sort()
with open(out, 'w', encoding='utf-8') as handle:
    handle.write('\n'.join(rows) + '\n')
print(len(rows))
PYEOF
}
dist_version() {    # dist_version DIR: the omnigent version that the environment DIR carries (from its dist-info folder, nothing is run), or none
  local d; d="$(ls -d "$1"/lib/python*/site-packages/omnigent-*.dist-info 2>/dev/null | head -1)"
  [ -n "$d" ] && basename "$d" | sed -E 's/^omnigent-(.*)\.dist-info$/\1/' || echo none
}
without_tmp() { tr ' ' '\n' | grep -v '\.tmp$' | grep -v '^$' | tr '\n' ' '; }   # the temporary file of an atomic write that was killed is a leftover, not a state
repair_run() {      # repair_run TAG [NAME=VALUE ...] -- ARGS: pi-omnigent repair ARGS in the world, foreground, logs TAG.json/.err, sets RC
  local tag="$1" extra=(); shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do extra+=("$1"); shift; done
  shift
  run_in "$PI" ${extra[@]+"${extra[@]}"} -- timeout --kill-after=15 "$TIMEOUT_SECONDS" "$PI/bin/pi-omnigent" repair "$@" > "$LOGS/$tag.json" 2> "$LOGS/$tag.err"
  RC=$?
}
status_json() {     # status_json TAG: pi-omnigent status into TAG.json
  in_world "$PI/bin/pi-omnigent" status > "$LOGS/$1.json" 2> "$LOGS/$1.err"
}
index_requests() { grep -c '"method"' "$INDEX_LOG" 2>/dev/null || true; }
assert_old_back() { # assert_old_back LABEL: after a completed way back: the old environment is live, file for file, guarded, and nothing is kept
  local label="$1" part; part="$(file_part "$1")"
  manifest "$TOOL" "$LOGS/$SC-$part.manifest" >/dev/null
  if cmp -s "$LOGS/$SC-old-tool.manifest" "$LOGS/$SC-$part.manifest"; then pass "$label: the live environment is the old one, file for file ($(wc -l < "$LOGS/$SC-old-tool.manifest") entries)"
  else fail "$label: the live environment is not the old one ($(wc -l < "$LOGS/$SC-$part.manifest") entries now, $(wc -l < "$LOGS/$SC-old-tool.manifest") before)"; fi
  expect_equal "$label: omnigent of the tool environment" "$(tool_version)" "$OLD_OMNIGENT"
  if guard_json "$LOGS/$SC-$part.guard.json"; then pass "$label: the maintenance guard, run on its own, accepts it (state $(jfield "$LOGS/$SC-$part.guard.json" state))"
  else fail "$label: the maintenance guard refused it: $(head -c 300 "$LOGS/$SC-$part.guard.json" 2>/dev/null)"; fi
  expect_equal "$label: nothing beside the environment under uv/tools" "$(names_in "$STATE/uv/tools")" "$tools_before"
  expect_equal "$label: nothing is kept (no replace/previous.json)" "$([ -e "$STATE/replace/previous.json" ] && echo present || echo absent)" absent
  expect_equal "$label: the newer release is held back (replace/attempt.json reason)" "$(jfield "$STATE/replace/attempt.json" upgrade.reason)" rollback-requested
}

# ---- R1 ------------------------------------------------------------------------------------------------------------------------------
r1_end_state() {    # r1_end_state: what a start left, as "no-change", "rolled-back" or "BAD: why"
  local v names rn why="" reason
  v="$(tool_version)"; names="$(names_in "$STATE/uv/tools")"; rn="$(names_in "$STATE/replace" | without_tmp)"
  reason="$(jfield "$STATE/replace/attempt.json" upgrade.reason)"
  [ -e "$STATE/replace/journal.json" ] && why="$why a journal is left;"
  case "$v" in
    "$NEW_OMNIGENT")      # the rollback did not happen: the new copy is live, the old one is kept under its own record, no request is left
      light_manifest "$TOOL" "$WORK/tmp/r1.live.lst" >/dev/null
      cmp -s "$WORK/tmp/r1.live.lst" "$LOGS/R1-ref-new.lst" || why="$why the live copy is not the new one as it was;"
      light_manifest "$STATE/uv/tools/omnigent.previous" "$WORK/tmp/r1.kept.lst" >/dev/null 2>&1
      cmp -s "$WORK/tmp/r1.kept.lst" "$LOGS/R1-ref-old.lst" || why="$why the kept copy is not the old one as it was;"
      [ "$names" = "$(tools_with_kept "$tools_before")" ] || why="$why uv/tools holds: $names;"
      [ "$rn" = "previous.json " ] || why="$why replace holds: $rn;"
      if ! cmp -s "$STATE/replace/previous.json" "$LOGS/R1-ref-previous.json"; then
        why="$why previous.json says $(jfield "$STATE/replace/previous.json" from) -> $(jfield "$STATE/replace/previous.json" to) kept at $(jfield "$STATE/replace/previous.json" keptAt) (wanted: as before the rollback, $OLD_OMNIGENT -> $NEW_OMNIGENT at $(jfield "$LOGS/R1-ref-previous.json" keptAt));"
      fi
      [ "$reason" = rollback-requested ] && why="$why the request is still recorded;"
      [ -z "$why" ] && echo no-change || echo "BAD:$why" ;;
    "$OLD_OMNIGENT")      # the rollback happened: the old release is live, nothing is kept, the newer one is held back
      light_manifest "$TOOL" "$WORK/tmp/r1.live.lst" >/dev/null
      cmp -s "$WORK/tmp/r1.live.lst" "$LOGS/R1-ref-old.lst" || why="$why the live copy is not the old one as it was;"
      [ "$names" = "$tools_before" ] || why="$why uv/tools holds: $names;"
      [ "$rn" = "attempt.json " ] || why="$why replace holds: $rn;"
      [ "$reason" = rollback-requested ] || why="$why the request is not recorded (reason '$reason');"
      [ "$(jfield "$STATE/replace/attempt.json" upgrade.from)" = "$OLD_OMNIGENT" ] && [ "$(jfield "$STATE/replace/attempt.json" upgrade.to)" = "$NEW_OMNIGENT" ] \
        || why="$why the request is for $(jfield "$STATE/replace/attempt.json" upgrade.from) -> $(jfield "$STATE/replace/attempt.json" upgrade.to);"
      guard_json "$WORK/tmp/r1.guard.json" || why="$why the guard refuses it;"
      [ -z "$why" ] && echo rolled-back || echo "BAD:$why" ;;
    *) echo "BAD: the live environment reports '$v'; uv/tools holds: $names" ;;
  esac
}
r1_death() {        # r1_death: the picture right after the kill, on one line (nothing is run)
  local d="$STATE/uv/tools" j="$STATE/replace/journal.json" parts=""
  parts="live $(dist_version "$TOOL"), aside $([ -e "$d/omnigent.aside" ] && dist_version "$d/omnigent.aside" || echo no)"
  parts="$parts, kept $([ -e "$d/omnigent.previous" ] && dist_version "$d/omnigent.previous" || echo no), discard $([ -e "$d/omnigent.discard" ] && echo yes || echo no)"
  parts="$parts, previous.json $([ -f "$STATE/replace/previous.json" ] && echo "$(jfield "$STATE/replace/previous.json" from)->$(jfield "$STATE/replace/previous.json" to)" || echo no)"
  parts="$parts, journal $([ -f "$j" ] && echo "$(jfield "$j" phase)/$([ "$(jfield "$j" rollback)" = true ] && echo way-back || echo replacement)" || echo no)"
  parts="$parts, request $([ -f "$STATE/replace/attempt.json" ] && jfield "$STATE/replace/attempt.json" upgrade.reason || echo no)"
  printf '%s' "$parts"
}
restore_snapshot() { remove_tree "$PI"; cp -a "$WORK/R1/snapshot" "$PI" || die "scenario R1: cannot copy the snapshot of the world"; }

scenario_r1() {
  begin_scenario R1 "pi-omnigent repair --rollback killed (SIGKILL) just before each change it makes below the state directory, the next start follows, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  start_index R1
  point_uv_at "$PI" "$INDEX_URL"
  install_dependencies "$PI" R1-upgrade --update "UV_DEFAULT_INDEX=$INDEX_URL"
  expect_equal "the replacement before the sweep: exit status" "$RC" 0
  expect_equal "the replacement before the sweep: omnigent of the tool environment" "$(tool_version)" "$NEW_OMNIGENT"
  [ "$(index_requests)" -ge 1 ] && pass "the index was used by the replacement ($(index_requests) requests): a start that asks it for nothing is a start that downloads nothing" || fail "the index saw no request of the replacement: the checks of the sweep that nothing is downloaded would mean nothing"
  expect_equal "the old copy is kept: replace/previous.json from" "$(jfield "$STATE/replace/previous.json" from)" "$OLD_OMNIGENT"
  expect_equal "the old copy is kept: replace/previous.json to" "$(jfield "$STATE/replace/previous.json" to)" "$NEW_OMNIGENT"
  light_manifest "$TOOL" "$LOGS/R1-ref-new.lst" >/dev/null
  light_manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/R1-ref-old.lst" >/dev/null
  cp -p "$STATE/replace/previous.json" "$LOGS/R1-ref-previous.json"
  cp -a "$PI" "$WORK/R1/snapshot" || die "scenario R1: cannot copy the world ($(free_mb) MiB free)"
  say "  world after the replacement: $(du -sm "$PI" | cut -f1) MiB; a copy of it is restored before every run; $(free_mb) MiB free"

  # one rollback that is not stopped: it counts the changes, and it is the way back that M of the earlier rehearsals did by hand
  restore_snapshot
  local preload="NODE_OPTIONS=--import=$CRASH_AT" count_log="$LOGS/R1-count.log"
  rm -f "$count_log"
  repair_run R1-count "$preload" "REHEARSAL_CRASH_ROOT=$STATE" REHEARSAL_CRASH_AT=0 "REHEARSAL_CRASH_LOG=$count_log" -- --rollback
  local total; total="$(grep -Ec '^[0-9]+ [0-9]+ ' "$count_log" 2>/dev/null || true)"; total="${total:-0}"
  say "  the rollback that is not stopped: status $RC, $total changes below the state directory (made by $(grep -c ' end ' "$count_log" 2>/dev/null || true) process(es) of the command: its own and the helper that takes the kernel lock)"
  expect_equal "an unstopped rollback: exit status" "$RC" 0
  expect_equal "an unstopped rollback: ok" "$(jfield "$LOGS/R1-count.json" ok)" true
  expect_equal "an unstopped rollback: rolledBack.from" "$(jfield "$LOGS/R1-count.json" rolledBack.from)" "$NEW_OMNIGENT"
  expect_equal "an unstopped rollback: rolledBack.to" "$(jfield "$LOGS/R1-count.json" rolledBack.to)" "$OLD_OMNIGENT"
  [ "$total" -ge 20 ] && pass "the rollback makes $total changes below the state directory (the plugin's own sweep on test doubles: 43)" || fail "only $total changes were counted: the count does not work"
  assert_old_back "after an unstopped rollback"
  repair_run R1-second -- --rollback
  expect_equal "a second --rollback: exit status is not 0" "$([ "$RC" != 0 ] && echo yes || echo no)" yes
  expect_equal "a second --rollback answers" "$(jfield "$LOGS/R1-second.json" issue.code)" ROLLBACK_UNAVAILABLE
  install_dependencies "$PI" R1-plain "UV_DEFAULT_INDEX=$INDEX_URL"
  expect_equal "a plain start after the rollback: exit status" "$RC" 0
  say "  a plain start after the rollback: steps: $(steps_text "$LOGS/R1-plain.json")"
  case "$(steps_text "$LOGS/R1-plain.json")" in *"omnigent update blocked"*) pass "a plain start after the rollback does not install the newer release (omnigent update blocked)" ;; *) fail "a plain start after the rollback: no 'omnigent update blocked' step" ;; esac
  assert_old_back "after a plain start"
  install_dependencies "$PI" R1-update --update "UV_DEFAULT_INDEX=$INDEX_URL"
  expect_equal "--update after the rollback: exit status" "$RC" 0
  assert_new_done "after --update following the rollback"

  if [ "$total" -lt 20 ]; then
    say "  the sweep is not run: the count is $total"
  else
    local points="${UPGRADE_R1_POINTS:-}" n kinds_no=0 kinds_back=0 kinds_other=0 bad=0 requests_before requests_after trace state state_killed death kill_rc ran=0 left with_tmp=0
    if [ -z "$points" ]; then points="$(seq 1 "$total" | tr '\n' ' ')"; say "  sweep: killed before each of the $total changes, then a plain start (UPGRADE_R1_POINTS names other points)"
    else say "  sweep: only the points $points of $total (UPGRADE_R1_POINTS)"; fi
    for n in $points; do
      case "$n" in ''|*[!0-9]*) die "UPGRADE_R1_POINTS names '$n', which is not a number" ;; esac
      [ "$n" -ge 1 ] && [ "$n" -le "$total" ] || die "UPGRADE_R1_POINTS names point $n, and the rollback makes $total changes"
      restore_snapshot
      rm -f "$LOGS/R1-p$n.log"
      repair_run "R1-p$n-kill" "$preload" "REHEARSAL_CRASH_ROOT=$STATE" "REHEARSAL_CRASH_AT=$n" "REHEARSAL_CRASH_LOG=$LOGS/R1-p$n.log" -- --rollback
      kill_rc="$RC"
      trace="$(grep -E '^[0-9]+ [0-9]+ ' "$LOGS/R1-p$n.log" 2>/dev/null | tail -1 | cut -d' ' -f2-)"
      death="$(r1_death)"
      state_killed="$(r1_end_state)"
      requests_before="$(index_requests)"
      install_dependencies "$PI" "R1-p$n-next" "UV_DEFAULT_INDEX=$INDEX_URL"
      local problem="" nextjson="$LOGS/R1-p$n-next.json" busy=""
      if [ "$(jfield "$nextjson" error.code)" = OPERATION_BUSY ]; then
        # The killed command left the directory of the operation lock without its owner.json: it had made the directory and not yet the file
        # (a kill at the start), or it had taken the file away and not yet the directory (a kill at the very end, after the last change). The
        # plugin counts such a directory as alive for 60 seconds (it cannot tell whose it is), answers busy and changes nothing; the same start
        # after them goes on. The state must be one of the two valid ones, and the start that answered busy must not have changed it.
        local lock="$STATE/initialize.lock" mtime wait_s state_busy
        if [ -d "$lock" ] && [ ! -f "$lock/owner.json" ]; then
          state_busy="$(r1_end_state)"
          case "$state_busy" in
            no-change|rolled-back) ;;
            *) problem="$problem busy, and the state is neither of the two: ${state_busy#BAD:};" ;;
          esac
          [ "$state_busy" = "$state_killed" ] || problem="$problem the start that answered busy changed the state ($state_killed -> $state_busy);"
          mtime="$(stat -c %Y "$lock" 2>/dev/null || echo 0)"; wait_s=$((mtime + 61 - $(date +%s)))
          [ "$wait_s" -gt 0 ] && sleep "$wait_s"
          busy=" [the first start answered OPERATION_BUSY: the lock directory had no owner.json (not yet, or no longer); the second start, 61 s after the lock was made, follows]"
          install_dependencies "$PI" "R1-p$n-next2" "UV_DEFAULT_INDEX=$INDEX_URL"
          nextjson="$LOGS/R1-p$n-next2.json"
        else
          problem="$problem the next start answered OPERATION_BUSY and the lock has an owner;"
        fi
      fi
      requests_after="$(index_requests)"
      state="$(r1_end_state)"
      # the temporary file of an atomic write that was killed before its rename is junk that no start removes: it is not a state, it is listed
      left="$( { find "$STATE/replace" -maxdepth 1 -name '*.tmp'; find "$STATE/initialize.lock" -maxdepth 1 -name '*.tmp'; } 2>/dev/null | sed "s|^$STATE/||" | sort | tr '\n' ' ')"
      [ -z "$left" ] || with_tmp=$((with_tmp + 1))
      [ "$kill_rc" = 137 ] || problem="$problem the stopped rollback ended with status $kill_rc, not 137 (killed): the run made fewer than $n changes;"
      [ "${RC:-1}" = 0 ] || problem="$problem the next start exited with status $RC;"
      [ "$(jfield "$nextjson" ok)" = true ] || problem="$problem the next start says ok=$(jfield "$nextjson" ok);"
      [ "$requests_after" = "$requests_before" ] || problem="$problem the next start asked the index $((requests_after - requests_before)) time(s) (it downloads or installs);"
      ran=$((ran + 1))
      case "$state" in
        no-change)   kinds_no=$((kinds_no + 1)) ;;
        rolled-back) kinds_back=$((kinds_back + 1)) ;;
        *)           kinds_other=$((kinds_other + 1)); problem="$problem ${state#BAD:};" ;;
      esac
      # a state that was already one of the two valid ones when the process died (a kill before the first change, or after the last) is not
      # changed by the start that follows: in particular a rollback that was already done is not undone
      case "$state_killed" in
        no-change|rolled-back) [ "$state" = "$state_killed" ] || problem="$problem the state was $state_killed when the process died and the next start left it $state;" ;;
      esac
      if [ -z "$problem" ]; then pass "point $n/$total, killed before ${trace#* }: [$death] -> next start: $state$busy${left:+ [left behind, ignored: ${left% }]}"
      else bad=$((bad + 1)); fail "point $n/$total, killed before ${trace#* }: [$death] -> next start: $state$busy${left:+ [left behind, ignored: ${left% }]};$problem"; fi
    done
    say "  sweep result: $ran points, $kinds_no ended with no change (the new copy live, the old one kept under its own record), $kinds_back with the rollback done (the old release live, nothing kept, the newer one held back), $kinds_other otherwise; $bad of them with a problem; $with_tmp left a temporary file of a killed atomic write behind"
  fi
  stop_index
  unpoint_uv "$PI"
  if [ "$SC_FAIL" != 0 ]; then tail_of "$LOGS/R1-count.json" 20; tail_of "$LOGS/R1-count.err" 10; fi
  end_scenario
}

# ---- R2 ------------------------------------------------------------------------------------------------------------------------------
scenario_r2() {
  begin_scenario R2 "the old copy cannot be kept after the new one was accepted (replace/previous.json is a directory), plugin $NEW_PLUGIN_VERSION"
  prepare_world
  start_index R2
  point_uv_at "$PI" "$INDEX_URL"
  mkdir -p "$STATE/replace/previous.json/in-the-way"     # the record of the kept copy cannot be written: a file cannot be renamed over a directory that is not empty
  install_dependencies "$PI" R2-update --update "UV_DEFAULT_INDEX=$INDEX_URL"
  local json="$LOGS/R2-update.json"
  say "  the update: status $RC, steps: $(steps_text "$json"); says: $(report_text "$json" "$LOGS/R2-update.err" | tr '\n' '|' | head -c 600)"
  expect_equal "the update: exit status (the new copy is accepted)" "$RC" 0
  expect_equal "the update: ok" "$(jfield "$json" ok)" true
  expect_equal "the update: a step 'keep' that failed is reported" "$(step_status "$json" omnigent keep)" failed
  expect_equal "the update: maintenance guard" "$(jfield "$json" maintenancePreservation.ok)" true
  if report_text "$json" "$LOGS/R2-update.err" | grep -q 'still waits beside the tool folder'; then pass "the update says that the old copy still waits beside the tool folder"; else fail "the update does not say that the old copy waits"; fi
  if report_text "$json" "$LOGS/R2-update.err" | grep -q 'repair --rollback is not available until then'; then pass "the update says that --rollback is not available until then"; else fail "the update does not say that --rollback is not available"; fi
  expect_equal "omnigent of the tool environment: the new copy works" "$(tool_version)" "$NEW_OMNIGENT"
  if pins_differ "$PI/omnigent/requirements.lock" > "$LOGS/R2-pins.txt" 2>&1; then pass "every pin of the lock is installed ($(cat "$LOGS/R2-pins.txt"))"; else fail "pins: $(cat "$LOGS/R2-pins.txt")"; fi
  manifest "$STATE/uv/tools/omnigent.aside" "$LOGS/R2-aside.manifest" >/dev/null
  if cmp -s "$LOGS/R2-old-tool.manifest" "$LOGS/R2-aside.manifest"; then pass "the old copy waits beside the tool folder (omnigent.aside), file for file as it was"; else fail "omnigent.aside is not the old environment"; fi
  expect_equal "no omnigent.previous" "$([ -e "$STATE/uv/tools/omnigent.previous" ] && echo present || echo absent)" absent
  expect_equal "the journal of the unfinished replacement is there" "$([ -f "$STATE/replace/journal.json" ] && echo present || echo absent)" present
  status_json R2-status
  expect_equal "pi-omnigent status: the replacement is unfinished (upgrade.reason)" "$(jfield "$LOGS/R2-status.json" upgrade.reason)" replacing
  expect_equal "pi-omnigent status: ...from" "$(jfield "$LOGS/R2-status.json" upgrade.from)" "$OLD_OMNIGENT"
  expect_equal "pi-omnigent status: ...to" "$(jfield "$LOGS/R2-status.json" upgrade.to)" "$NEW_OMNIGENT"
  expect_equal "pi-omnigent status: no previousOmnigent (nothing is kept yet)" "$(jfield "$LOGS/R2-status.json" previousOmnigent.version)" '<missing>'
  light_manifest "$TOOL" "$LOGS/R2-live-1.lst" >/dev/null

  repair_run R2-rollback -- --rollback
  say "  repair --rollback while the old copy waits: status $RC; says: $(report_text "$LOGS/R2-rollback.json" "$LOGS/R2-rollback.err" | tr '\n' '|' | head -c 500)"
  expect_equal "--rollback while the old copy waits: exit status is not 0" "$([ "$RC" != 0 ] && echo yes || echo no)" yes
  expect_equal "--rollback while the old copy waits: it answers OMNIGENT_UPGRADE_PENDING (not ROLLBACK_UNAVAILABLE)" "$(jfield "$LOGS/R2-rollback.json" issue.code)" OMNIGENT_UPGRADE_PENDING
  if report_text "$LOGS/R2-rollback.json" "$LOGS/R2-rollback.err" | grep -Eiq 'earlier replacement|not finished|pi-omnigent repair'; then pass "--rollback while the old copy waits: it says that a replacement is not finished and what finishes it"; else fail "--rollback while the old copy waits: no word about the unfinished replacement"; fi
  light_manifest "$TOOL" "$LOGS/R2-live-2.lst" >/dev/null
  cmp -s "$LOGS/R2-live-1.lst" "$LOGS/R2-live-2.lst" && [ "$(tool_version)" = "$NEW_OMNIGENT" ] && [ -e "$STATE/uv/tools/omnigent.aside" ] && pass "--rollback while the old copy waits changed nothing" || fail "--rollback while the old copy waits changed something"

  local before_requests; before_requests="$(index_requests)"
  install_dependencies "$PI" R2-again --update "UV_DEFAULT_INDEX=$INDEX_URL"
  say "  an explicit --update while the old copy waits: status $RC, steps: $(steps_text "$LOGS/R2-again.json"); says: $(report_text "$LOGS/R2-again.json" "$LOGS/R2-again.err" | tr '\n' '|' | head -c 500)"
  expect_equal "--update while the old copy waits: exit status is not 0" "$([ "$RC" != 0 ] && echo yes || echo no)" yes
  expect_equal "--update while the old copy waits: ok" "$(jfield "$LOGS/R2-again.json" ok)" false
  expect_equal "--update while the old copy waits: upgrade.reason" "$(jfield "$LOGS/R2-again.json" upgrade.reason)" copy-waiting
  if report_text "$LOGS/R2-again.json" "$LOGS/R2-again.err" | grep -Eiq 'earlier replacement was not finished'; then pass "--update while the old copy waits: it says that the earlier replacement was not finished"; else fail "--update while the old copy waits: no word about the unfinished replacement"; fi
  if report_text "$LOGS/R2-again.json" "$LOGS/R2-again.err" | grep -q 'pi-omnigent repair'; then pass "--update while the old copy waits: it names pi-omnigent repair"; else fail "--update while the old copy waits: it does not name pi-omnigent repair"; fi
  expect_equal "--update while the old copy waits: nothing was downloaded (requests to the index)" "$(($(index_requests) - before_requests))" 0
  light_manifest "$TOOL" "$LOGS/R2-live-3.lst" >/dev/null
  cmp -s "$LOGS/R2-live-1.lst" "$LOGS/R2-live-3.lst" && [ -e "$STATE/uv/tools/omnigent.aside" ] && pass "--update while the old copy waits changed nothing" || fail "--update while the old copy waits changed something"

  install_dependencies "$PI" R2-next "UV_DEFAULT_INDEX=$INDEX_URL"
  say "  the next plain start, the cause still there: status $RC, steps: $(steps_text "$LOGS/R2-next.json"); says: $(report_text "$LOGS/R2-next.json" "$LOGS/R2-next.err" | tr '\n' '|' | head -c 400)"
  expect_equal "the next start, the cause still there: exit status" "$RC" 0
  expect_equal "the next start, the cause still there: the interrupted replacement is" "$(step_status "$LOGS/R2-next.json" omnigent recovery)" committed
  expect_equal "the next start, the cause still there: it says again that the old copy could not be kept (step keep)" "$(step_status "$LOGS/R2-next.json" omnigent keep)" failed
  expect_equal "the next start, the cause still there: the new copy stays" "$(tool_version)" "$NEW_OMNIGENT"
  expect_equal "the next start, the cause still there: the old copy still waits" "$([ -e "$STATE/uv/tools/omnigent.aside" ] && echo present || echo absent)" present

  remove_tree "$STATE/replace/previous.json"           # the cause goes away
  install_dependencies "$PI" R2-fixed "UV_DEFAULT_INDEX=$INDEX_URL"
  say "  the next plain start, the cause gone: status $RC, steps: $(steps_text "$LOGS/R2-fixed.json")"
  expect_equal "the next start, the cause gone: exit status" "$RC" 0
  expect_equal "the next start, the cause gone: the interrupted replacement is" "$(step_status "$LOGS/R2-fixed.json" omnigent recovery)" committed
  expect_equal "the next start, the cause gone: no failed step 'keep'" "$(step_status "$LOGS/R2-fixed.json" omnigent keep)" '<none>'
  assert_new_done "after the next start, the cause gone"
  expect_equal "replace/previous.json: from" "$(jfield "$STATE/replace/previous.json" from)" "$OLD_OMNIGENT"
  expect_equal "replace/previous.json: to" "$(jfield "$STATE/replace/previous.json" to)" "$NEW_OMNIGENT"
  expect_equal "no aside copy and no journal are left" "$([ -e "$STATE/uv/tools/omnigent.aside" ] || [ -e "$STATE/replace/journal.json" ] && echo left || echo none)" none
  status_json R2-status2
  expect_equal "pi-omnigent status: previousOmnigent.version" "$(jfield "$LOGS/R2-status2.json" previousOmnigent.version)" "$OLD_OMNIGENT"
  expect_equal "pi-omnigent status: the replacement is no longer unfinished" "$(jfield "$LOGS/R2-status2.json" upgrade.reason)" '<missing>'
  repair_run R2-back -- --rollback
  expect_equal "--rollback after the old copy was kept: exit status" "$RC" 0
  expect_equal "--rollback after the old copy was kept: ok" "$(jfield "$LOGS/R2-back.json" ok)" true
  assert_old_back "after --rollback"
  stop_index
  unpoint_uv "$PI"
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 30; tail_of "$LOGS/R2-update.err" 10; fi
  end_scenario
}

# ---- R3 ------------------------------------------------------------------------------------------------------------------------------
scenario_r3() {
  begin_scenario R3 "an explicit --update on an install that is on $NEW_OMNIGENT already, the old copy kept, plugin $NEW_PLUGIN_VERSION"
  prepare_world
  install_dependencies "$PI" R3-upgrade --update
  expect_equal "the replacement: exit status" "$RC" 0
  assert_new_done "after the replacement"
  cp -p "$STATE/replace/previous.json" "$LOGS/R3-previous-before.json"
  status_json R3-status-before
  expect_equal "the kept copy's record: schema" "$(jfield "$STATE/replace/previous.json" schema)" 1
  expect_equal "the kept copy's record: from" "$(jfield "$STATE/replace/previous.json" from)" "$OLD_OMNIGENT"
  expect_equal "the kept copy's record: to" "$(jfield "$STATE/replace/previous.json" to)" "$NEW_OMNIGENT"
  expect_equal "the kept copy's record: links is a list" "$(jfield "$STATE/replace/previous.json" links | cut -c1-1)" '['
  local kept_since kept_until; kept_since="$(jfield "$LOGS/R3-status-before.json" previousOmnigent.since)"; kept_until="$(jfield "$LOGS/R3-status-before.json" previousOmnigent.until)"
  expect_equal "the kept copy's window: until is since + 7 days" "$(python3 -I -B -c 'import sys,datetime as d; p=lambda s: d.datetime.fromisoformat(s.replace("Z","+00:00")); print(int((p(sys.argv[2])-p(sys.argv[1])).total_seconds()))' "$kept_since" "$kept_until" 2>/dev/null)" 604800
  say "  the kept copy: $OLD_OMNIGENT, replaced by $NEW_OMNIGENT, kept since $kept_since until $kept_until"

  install_dependencies "$PI" R3-again --update
  local json="$LOGS/R3-again.json"
  say "  an explicit --update on the install that is on $NEW_OMNIGENT already: status $RC, steps: $(steps_text "$json"); says: $(report_text "$json" "$LOGS/R3-again.err" | tr '\n' '|' | head -c 400)"
  expect_equal "the explicit --update: exit status" "$RC" 0
  expect_equal "the explicit --update: ok" "$(jfield "$json" ok)" true
  expect_equal "the explicit --update: maintenance guard" "$(jfield "$json" maintenancePreservation.ok)" true
  expect_equal "the explicit --update: no step 'keep' failed" "$(step_status "$json" omnigent keep)" '<none>'
  assert_new_done "after the explicit --update"
  if cmp -s "$STATE/replace/previous.json" "$LOGS/R3-previous-before.json"; then pass "the record of the kept copy (replace/previous.json) is byte for byte as it was"
  else fail "the record of the kept copy changed: before $(tr -d '\n ' < "$LOGS/R3-previous-before.json" | head -c 200); now $(tr -d '\n ' < "$STATE/replace/previous.json" | head -c 200)"; fi
  status_json R3-status-after
  expect_equal "pi-omnigent status: previousOmnigent.version" "$(jfield "$LOGS/R3-status-after.json" previousOmnigent.version)" "$OLD_OMNIGENT"
  expect_equal "pi-omnigent status: previousOmnigent.replacedBy" "$(jfield "$LOGS/R3-status-after.json" previousOmnigent.replacedBy)" "$NEW_OMNIGENT"
  expect_equal "pi-omnigent status: the window (since) is the same" "$(jfield "$LOGS/R3-status-after.json" previousOmnigent.since)" "$kept_since"
  expect_equal "pi-omnigent status: the window (until) is the same" "$(jfield "$LOGS/R3-status-after.json" previousOmnigent.until)" "$kept_until"
  expect_equal "nothing of the same-release copy is left (no aside copy, no journal, nothing discarded)" "$([ -e "$STATE/uv/tools/omnigent.aside" ] || [ -e "$STATE/uv/tools/omnigent.discard" ] || [ -e "$STATE/replace/journal.json" ] && echo left || echo none)" none

  install_dependencies "$PI" R3-plain
  expect_equal "a plain start after it: exit status" "$RC" 0
  expect_equal "a plain start after it: changed" "$(jfield "$LOGS/R3-plain.json" changed)" false
  manifest "$STATE/uv/tools/omnigent.previous" "$LOGS/R3-kept-plain.manifest" >/dev/null
  if cmp -s "$LOGS/R3-old-tool.manifest" "$LOGS/R3-kept-plain.manifest"; then pass "a plain start after it: the kept copy is still the old environment, file for file"; else fail "a plain start after it changed the kept copy"; fi

  repair_run R3-back -- --rollback
  expect_equal "--rollback after the explicit --update: exit status" "$RC" 0
  expect_equal "--rollback after the explicit --update: ok" "$(jfield "$LOGS/R3-back.json" ok)" true
  expect_equal "--rollback after the explicit --update: rolledBack.to" "$(jfield "$LOGS/R3-back.json" rolledBack.to)" "$OLD_OMNIGENT"
  assert_old_back "after --rollback"
  if [ "$SC_FAIL" != 0 ]; then tail_of "$json" 30; tail_of "$LOGS/R3-again.err" 10; fi
  end_scenario
}

# ---- run -------------------------------------------------------------------------------------------------------------------------
RAN=""
for scenario in $SCENARIOS; do
  case "$scenario" in
    A) scenario_a; RAN="$RAN A" ;;
    B) scenario_b; RAN="$RAN B" ;;
    G1) scenario_g1; RAN="$RAN G1" ;;
    G2) scenario_g2; RAN="$RAN G2" ;;
    G3) scenario_g3; RAN="$RAN G3" ;;
    G4) scenario_g4; RAN="$RAN G4" ;;
    K) scenario_k; RAN="$RAN K" ;;
    R1) scenario_r1; RAN="$RAN R1" ;;
    R2) scenario_r2; RAN="$RAN R2" ;;
    R3) scenario_r3; RAN="$RAN R3" ;;
    *) die "unknown scenario '$scenario' (one or more of: $KNOWN_SCENARIOS)" ;;
  esac
done

say ""
say "== upgrade-rehearsal: summary (plugin $NEW_PLUGIN_VERSION$([ "$CANDIDATE" = 1 ] && printf ', archive %s' "${NEW_PLUGIN_SHA:0:12}"), old world $OLD_COMMIT)"
status=0
for scenario in $RAN; do
  if [ "${SC_OK[$scenario]}" = 1 ]; then say "  scenario $scenario: PASSED (${RESULT[$scenario]})"
  else
    status=1
    if [ "$scenario" = B ] && without_restore; then
      say "  scenario $scenario: FAILED (${RESULT[$scenario]}) -- EXPECTED: plugin $NEW_PLUGIN_VERSION has no restore (review upgrade-path F1); this is the gap, not a flaw of the rehearsal"
    else
      say "  scenario $scenario: FAILED (${RESULT[$scenario]})"
    fi
  fi
done
if [ "${#FAILED[@]}" -gt 0 ]; then
  say "  failed checks:"
  for line in "${FAILED[@]}"; do say "    $line"; done
fi
say "  logs: $LOGS"
exit "$status"
