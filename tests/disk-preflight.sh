#!/bin/bash
# The disk space check that install.sh makes before it changes anything (lib/common.sh pa_check_disk).
#
# Why this exists. A fresh install writes about 5.8 GB: the ten steps with the wheels that the Omnigent stage
# fetches are about 5 GB, the Omnigent that the plugin installs for itself when Pi Web starts is another 0.7 GB,
# and the downloads they leave in npm's cache come on top. A disk that is too small used to show up in the middle
# of it: the stages replace the plugin and the Pi Web tree one after the other, so the machine was left half
# updated, and the plugin's own install failed with a uv error that never said the disk was full. The check asks
# first and refuses with the numbers.
#
# It also asks for what the plugin needs when it replaces an Omnigent that is there (0.2.19 moves it from 0.16.0 to
# 0.23.0): the plugin does not start unless 1 GiB is free at that moment, after the stages have written what stays
# (src/upgrade.mjs UPGRADE_MIN_FREE_BYTES). Without that a disk with 2.1 to 2.3 GB free passed this check, and the
# Omnigent stayed on 0.16.0 with the replacement deferred (OMNIGENT_UPGRADE_PENDING, low-disk) -- section J.
#
#   tests/disk-preflight.sh
#
# The same file holds the check of the install root that comes before it (lib/common.sh pa_check_install_root, section K): over a
# path with a blank in it the stage omnigent, which cannot work there, is refused with the cause before the disk is asked about
# anything and before anything is changed, and every other stage goes on, with a warning.
#
# Hermetic: a stand-in `df` says how much is free, PI_AGENT_HOME is a directory under a temporary one, and no
# stage is ever run (a refusal happens before the first, and the pass cases end in an unknown stage name).
# Section H runs the real install.sh, and that is safe only while the check under test does refuse. So every
# program that a stage would use (curl, wget, git, npm, npx, uv, node, tar, sudo, apt-get, dnf, brew) is a
# stand-in there, first on the PATH, that logs its call and fails: a check that stopped working ends the run with
# a FAIL that names the call, instead of downloading Node, building Pi Web or, on a machine that lacks a
# prerequisite, running sudo apt-get.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()  { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
die() { printf 'disk-preflight tests: %s\n' "$*" >&2; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pi-agent-disk-test.XXXXXX")" || die "cannot create a work directory"
trap 'rm -rf "${WORK:?}"' EXIT

# The stand-in df. `df -Pk DIR` answers with one file system whose Available column is FAKE_DF_KIB, and writes the
# directory it was asked about to FAKE_DF_LOG. FAKE_DF_FAIL makes it fail, FAKE_DF_JUNK makes it answer nonsense.
BIN="$WORK/bin"; mkdir -p "$BIN"
cat > "$BIN/df" <<'EOF'
#!/bin/sh
echo "$*" >> "${FAKE_DF_LOG:-/dev/null}"
[ -z "${FAKE_DF_FAIL:-}" ] || exit 1
printf 'Filesystem     1024-blocks      Used Available Capacity Mounted on\n'
printf 'fake             999999999 111111111 %s      10%% /fake\n' "${FAKE_DF_JUNK:-$FAKE_DF_KIB}"
EOF
chmod 755 "$BIN/df"
# The stand-in du: the real one, unless FAKE_DU_FAIL is set (a copy kept by the plugin whose size cannot be measured).
cat > "$BIN/du" <<'EOF'
#!/bin/sh
[ -z "${FAKE_DU_FAIL:-}" ] || exit 1
exec /usr/bin/du "$@"
EOF
chmod 755 "$BIN/du"

PA="$WORK/under/pi-agent"            # does not exist: the check must look at its nearest parent that does
SAFE_PATH="$BIN:/usr/bin:/bin"
FAKE_HOME="$WORK/home"; mkdir -p "$FAKE_HOME"

# Stand-ins that fail, for section H: what a stage would run. Each logs "called: NAME ARGS" to GUARD_LOG and exits 1.
GUARD="$WORK/guard"; GUARD_LOG="$WORK/guard.log"; GUARD_TOOLS="curl wget git npm npx uv node tar sudo apt-get dnf brew"
mkdir -p "$GUARD"; : > "$GUARD_LOG"
for tool in $GUARD_TOOLS; do
  {
    printf '#!/bin/sh\n'
    printf 'printf '"'"'called: %s %%s\\n'"'"' "$*" >> "%s"\n' "$tool" "$GUARD_LOG"
    printf 'echo "disk-preflight test: %s was started, so the disk check did not stop install.sh before its first stage" >&2\n' "$tool"
    printf 'exit 1\n'
  } > "$GUARD/$tool"
  chmod 755 "$GUARD/$tool"
done
GUARDED_PATH="$GUARD:$SAFE_PATH"

# check MIB STAGE... : pa_check_disk for these stages with MIB free. Sets OUT and RC. Extra variables for the
# environment come before, in the array ENVX.
ENVX=()
check() {
  local mib="$1"; shift
  OUT="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$PA" FAKE_DF_KIB="$((mib * 1024))" ${ENVX[@]+"${ENVX[@]}"} \
    bash -c 'set -euo pipefail; . "$1/lib/common.sh"; . "$1/lib/pins.sh"; shift; pa_check_disk "$@"' _ "$HERE" "$@" 2>&1)"
  RC=$?
}
# needed STAGE... : the MiB the check asks for (read from its refusal at 1 MiB free), or 0 when it did not ask.
needed() {
  check 1 "$@"
  printf '%s' "$OUT" | sed -n 's/^  needed: \([0-9][0-9]*\) MiB.*/\1/p' | head -1
}
# need VAR STAGE... : like needed, but VAR is set in this shell, so that OUT keeps the refusal and its table for row_of.
need() { local var="$1"; shift; needed "$@" > "$WORK/need.out"; read -r "$var" < "$WORK/need.out"; }
# stays_sum : the sum of the "stays" column of the table in the last refusal.
stays_sum() { printf '%s\n' "$OUT" | awk '/^    / && NF >= 3 && $(NF-1) ~ /^[0-9]+$/ && $NF ~ /^[0-9]+$/ { s += $(NF-1) } END { print s + 0 }'; }
has() { printf '%s' "$OUT" | grep -q -- "$1"; }

DEFAULT=(preflight node fetch piweb clis shared paseo omnigent wire)

echo "== A. how much is free"
# shellcheck disable=SC2016
got="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$PA" FAKE_DF_KIB=3145728 FAKE_DF_LOG="$WORK/df.log" \
  bash -c 'set -euo pipefail; . "$1/lib/common.sh"; pa_free_mib' _ "$HERE")"
[ "$got" = 3072 ] && ok "pa_free_mib turns df's 1024-byte blocks into MiB (3145728 KiB is 3072 MiB)" || no "pa_free_mib converts the df answer" "got '$got'"
[ "$(cat "$WORK/df.log")" = "-Pk $WORK" ] && ok "it asks about the nearest parent that exists, with the POSIX flags (df -Pk)" \
  || no "it asks about the nearest parent that exists" "df was called as: $(cat "$WORK/df.log")"
mkdir -p "$PA"; : > "$WORK/df.log"
env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$PA" FAKE_DF_KIB=1 FAKE_DF_LOG="$WORK/df.log" \
  bash -c 'set -euo pipefail; . "$1/lib/common.sh"; pa_free_mib' _ "$HERE" > /dev/null
[ "$(cat "$WORK/df.log")" = "-Pk $PA" ] && ok "once it exists it asks about PI_AGENT_HOME itself" || no "it asks about PI_AGENT_HOME itself" "$(cat "$WORK/df.log")"
rmdir "$PA" "$WORK/under"
got="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$PA" FAKE_DF_KIB=1 FAKE_DF_JUNK=lots \
  bash -c 'set -euo pipefail; . "$1/lib/common.sh"; pa_free_mib' _ "$HERE")"
[ -z "$got" ] && ok "an answer that is not a number is no answer (nothing printed)" || no "df answers nonsense" "got '$got'"

echo "== B. a first install (nothing there yet)"
FRESH_AGY="$(needed "${DEFAULT[@]}" antigravity service)"
FRESH="$(needed "${DEFAULT[@]}" service)"
[ "$FRESH_AGY" -ge 5400 ] && [ "$FRESH_AGY" -le 6200 ] && ok "all ten steps with Antigravity: $FRESH_AGY MiB, the 'about 6 GB' of the docs" \
  || no "a fresh install with Antigravity needs about 6 GB" "asked for $FRESH_AGY MiB"
needed "${DEFAULT[@]}" antigravity service > /dev/null; sum="$(stays_sum)"
[ "$((sum + 256))" -eq "$FRESH_AGY" ] && ok "nothing is released along the way, so the need is what stays on disk ($sum) plus 256 MiB to spare" \
  || no "the need of a fresh install is the sum of what stays, plus the margin" "stays $sum, needed $FRESH_AGY"
[ "$FRESH" -ge 4700 ] && [ "$FRESH" -le 5500 ] && [ "$FRESH" -lt "$FRESH_AGY" ] && ok "without Antigravity (a user's own agy): $FRESH MiB, less" \
  || no "a fresh install without Antigravity needs less" "$FRESH vs $FRESH_AGY"
for what in "Node.js" "Pi Web" "Claude Code and Codex" "the shared runtime" "the Paseo runtime" "the Omnigent venv, Python and the wheel cache" "Omnigent, installed by the plugin"; do
  needed "${DEFAULT[@]}" service > /dev/null
  has "$what" && ok "the table names: $what" || no "the table names: $what" "$OUT"
done
n="$(needed preflight service)"
[ "$n" -ge 1200 ] && [ "$n" -le 1700 ] && ok "just the service step: the plugin's own Omnigent is what it needs, with its wheels, as no stage of this run fetches them ($n MiB)" || no "the service step alone" "$n"
n="$(needed preflight wire)"
[ "$n" -ge 300 ] && [ "$n" -le 400 ] && ok "just the wire step: $n MiB" || no "the wire step alone" "$n"
check 1 preflight
[ "$RC" -eq 0 ] && [ -z "$OUT" ] && ok "a step list with nothing worth counting (preflight) is not checked, and says nothing" || no "preflight alone is not checked" "rc=$RC $OUT"

echo "== C. a run over an existing install"
mkdir -p "$PA/node/bin" "$PA/plugins/pi-omnigent-plugin" "$PA/piweb/lib/node_modules/@agegr/pi-web" "$PA/clis/claude/node_modules/.bin" \
  "$PA/shared-runtime" "$PA/paseo-runtime" "$PA/omnigent/venv/bin" "$PA/bin" "$PA/clis/antigravity"
for f in node/bin/node clis/claude/node_modules/.bin/claude omnigent/venv/bin/python bin/pi-agent; do : > "$PA/$f"; chmod 755 "$PA/$f"; done
ln -s v1 "$PA/clis/antigravity/current"
DATA="$PA/data/omnigent-plugin/uv/tools/omnigent/lib/python3.12/site-packages"
mkdir -p "$DATA/omnigent-$PIN_OMNIGENT_VERSION.dist-info"
AGAIN="$(needed "${DEFAULT[@]}" service)"
[ "$AGAIN" -ge 1900 ] && [ "$AGAIN" -le 2300 ] && ok "all steps again, Pi Web built from source: $AGAIN MiB (it is built next to the old one)" \
  || no "an update that builds Pi Web needs about 2 GB" "$AGAIN"
[ "$AGAIN" -lt "$FRESH" ] && ok "far less than a first install ($FRESH)" || no "an update needs less than a first install" "$AGAIN vs $FRESH"
ENVX=(PI_AGENT_PIWEB_ARTIFACT=/x/pi-web-linux-x64.tar.gz)
ART="$(needed "${DEFAULT[@]}" service)"; ENVX=()
[ "$ART" -lt "$AGAIN" ] && [ "$ART" -ge 1400 ] && ok "with a prebuilt Pi Web (the macOS package's way) the busiest moment is lower: $ART MiB" \
  || no "a prebuilt Pi Web is a smaller update" "$ART vs $AGAIN"
needed "${DEFAULT[@]}" antigravity service > /dev/null
has "^    Antigravity" && no "an Antigravity that is installed is not downloaded again" "$OUT" || ok "an installed Antigravity adds nothing (the stage downloads only when it is not the pinned one)"
rm "$PA/clis/antigravity/current"
needed antigravity > /dev/null
has "^    Antigravity" && ok "...and it counts when it is not installed" || no "an Antigravity that is not installed counts" "$OUT"
ln -s v1 "$PA/clis/antigravity/current"

echo "== D. the Omnigent that the plugin installs for itself"
# The rows of the table in the last refusal. row_of FRAGMENT prints "stays extra" of the first row whose label has it;
# line_of FRAGMENT prints the line it is on. The numbers are those of lib/common.sh (PA_PLUGIN_*, measured 2026-12-18):
# the new environment 580, the old one 565, 325 of wheels that the cache of such a host does not have yet, and the room that
# the plugin wants free before it starts, from its own rule (replacementDisk in src/upgrade.mjs): the old copy, a new copy
# of at least 600, the copy that an earlier replacement still keeps (none here) and 1 GiB beside them: 565 + 600 + 0 + 1024 =
# 2189. The old copy is not deleted after a replacement (the plugin keeps it as the way back, for up to 7 days), so the
# replacement row leaves the whole new environment: 580, and 325 more for the wheels that the cache lacks.
row_of()  { printf '%s\n' "$OUT" | awk -v want="$1" '/^    / && index($0, want) { print $(NF-1), $NF; exit }'; }
line_of() { printf '%s\n' "$OUT" | awk -v want="$1" '/^    / && index($0, want) { print NR; exit }'; }
plugin_dir() { rm -rf "$PA/data"; [ -z "${1:-}" ] || mkdir -p "$PA/data/omnigent-plugin/uv/tools/omnigent/lib/python3.12/site-packages/omnigent-$1.dist-info"; }

plugin_dir "$PIN_OMNIGENT_VERSION"
need SAME wire service
[ -z "$(row_of 'plugin')" ] && ok "the pinned release there: the table has no row for the plugin" || no "the pinned release there needs nothing" "$(row_of 'plugin')"

plugin_dir 0.16.0
need OLD wire service
[ "$(row_of 'the room the plugin wants')" = "0 2189" ] && ok "another release there: the plugin does not start unless the old copy, a new copy and 1 GiB are free (565 + 600 + 1024), a row of its own (nothing stays, 2189 extra)" || no "the room row" "$(row_of 'the room the plugin wants')"
[ "$(row_of 'replaced by the plugin')" = "905 0" ] \
  && ok "...and the replacement row has the measured numbers: 905 stay (the whole new environment, 580, because the old copy is kept as the way back, and 325 for the wheels that the cache lacks), nothing extra" \
  || no "the replacement row" "$(row_of 'replaced by the plugin')"
[ "$(line_of 'the room the plugin wants')" -lt "$(line_of 'replaced by the plugin')" ] && ok "...the room first: the plugin asks for it before it writes anything" || no "the room comes first" "$OUT"
[ "$OLD" = "$((5 + 2189 + 256))" ] && ok "...so the need is what the steps before it leave (wire, 5), the 2189 the plugin wants, and 256 to spare: $OLD MiB" \
  || no "the need with another release there" "5 + 2189 + 256 = $((5 + 2189 + 256)), asked for $OLD"
[ "$((OLD - SAME))" -ge 2000 ] && ok "...$((OLD - SAME)) MiB more than with the pinned release there: the room that used to be missing, so that a disk passed and the plugin then deferred the replacement" || no "the plugin's room is in the need" "pinned $SAME, other release $OLD"

need OLD_WARM wire omnigent service
[ "$(row_of 'replaced by the plugin')" = "580 0" ] && ok "with an omnigent stage in the run the wheels are in the plugin's cache before it starts: the replacement leaves the new environment, 580" || no "the replacement row with the cache filled first" "$(row_of 'replaced by the plugin')"
[ "$OLD_WARM" = "$((5 + $(row_of 'the Omnigent venv' | cut -d' ' -f1) + 2189 + 256))" ] && ok "...the need is still the steps before it, the plugin's room and the margin: $OLD_WARM MiB" || no "the need with the cache filled first" "$OLD_WARM, omnigent row '$(row_of 'the Omnigent venv')'"

# A copy that an earlier replacement still keeps (uv/tools/omnigent.previous) is counted by the plugin's own rule (keptBytes in
# replacementDisk: old copy + the larger of that and 600 + the kept copy + 1 GiB), and is deleted when the new copy is accepted.
# The real one is about 565 MiB; here a few MiB of zeros stand for it, and the expected size is read from the same du.
plugin_dir 0.16.0
KEPT_DIR="$PA/data/omnigent-plugin/uv/tools/omnigent.previous"
mkdir -p "$KEPT_DIR"; dd if=/dev/zero of="$KEPT_DIR/blob" bs=1048576 count=7 2> /dev/null
kept_mib="$(( ( $(du -sk "$KEPT_DIR" | cut -f1) + 1023) / 1024 ))"
need KEPT wire service
[ "$kept_mib" -ge 7 ] && [ "$kept_mib" -le 9 ] && [ "$(row_of 'the room the plugin wants')" = "0 $((2189 + kept_mib))" ] \
  && ok "a copy kept by an earlier replacement ($kept_mib MiB here) is part of the room the plugin wants: 2189 + $kept_mib" || no "the room with a kept copy" "kept $kept_mib MiB, row '$(row_of 'the room the plugin wants')'"
has "the room the plugin wants: old copy, new copy, the copy kept before, 1 GiB free" && ok "...and the row says so" || no "the room row names the kept copy" "$OUT"
[ "$(row_of 'replaced by the plugin')" = "$((580 - kept_mib + 325)) $kept_mib" ] \
  && ok "...the kept copy is deleted when the new one is accepted: it comes off what the replacement leaves ($((580 - kept_mib + 325))) and counts as extra until then ($kept_mib)" \
  || no "the replacement row with a kept copy" "$(row_of 'replaced by the plugin')"
[ "$KEPT" = "$((5 + 2189 + kept_mib + 256))" ] && ok "...so the need grows by that much: $KEPT MiB" || no "the need with a kept copy" "$KEPT vs $((5 + 2189 + kept_mib + 256))"
ENVX=(FAKE_DU_FAIL=1); need KEPT_BLIND wire service; ENVX=()
[ "$(row_of 'the room the plugin wants')" = "0 $((2189 + 600))" ] && [ "$(row_of 'replaced by the plugin')" = "325 580" ] \
  && ok "a kept copy that cannot be measured counts as 600 MiB, as the plugin takes ENV_ESTIMATE_BYTES then: 2789 room, the new environment as extra until it is deleted" \
  || no "an unmeasurable kept copy" "room '$(row_of 'the room the plugin wants')' replacement '$(row_of 'replaced by the plugin')'"
rm -rf "$KEPT_DIR"
need NOKEPT wire service
[ "$NOKEPT" = "$OLD" ] && ok "...and without that folder the need is the one without a kept copy again ($OLD MiB)" || no "no kept copy, no change" "$NOKEPT vs $OLD"

plugin_dir
need NONE wire service
[ "$(row_of 'installed by the plugin')" = "1200 0" ] && ok "none there: its tool venv and the wheels (1200), as no stage of this run fetches them" || no "none there, no stage fills the cache" "$(row_of 'installed by the plugin')"
[ "$(row_of 'the room the plugin wants')" = "" ] && ok "...and no room row: the plugin asks for it only before it replaces an Omnigent, not before it installs one" || no "no room row for a first install" "$(row_of 'the room the plugin wants')"
need _ wire omnigent service
[ "$(row_of 'installed by the plugin')" = "700 0" ] && ok "...700 when an omnigent stage of the run fills the cache first" || no "none there, the cache filled first" "$(row_of 'installed by the plugin')"
need NOSVC wire
[ "$((NONE - NOSVC))" -ge 1000 ] && [ "$NOSVC" -le "$SAME" ] && ok "no service step in the list: no allowance for the plugin at all" || no "no allowance without the service step" "$NOSVC vs $SAME"

# PI_AGENT_DATA_DIR is where the plugin looks, PI_AGENT_HOME/data is where the stage writes
mkdir -p "$PA/elsewhere/omnigent-plugin/uv/tools/omnigent/lib/python3.12/site-packages/omnigent-$PIN_OMNIGENT_VERSION.dist-info"
ENVX=(PI_AGENT_DATA_DIR="$PA/elsewhere")
[ "$(needed wire service)" = "$SAME" ] && ok "PI_AGENT_DATA_DIR moves the place it looks (the pinned release found there: no allowance)" || no "PI_AGENT_DATA_DIR is followed" "$(needed wire service) vs $SAME"
rm -rf "$PA/elsewhere"; mkdir -p "$PA/elsewhere/omnigent-plugin/uv/tools/omnigent/lib/python3.12/site-packages/omnigent-0.16.0.dist-info"
needed wire omnigent service > /dev/null
[ "$(row_of 'replaced by the plugin')" = "905 0" ] && ok "...and then the wheels that the stage fetches are not where the plugin looks: its row keeps its own 905" || no "a data directory elsewhere is not filled by the stage" "$(row_of 'replaced by the plugin')"
ENVX=(); rm -rf "$PA/elsewhere"

echo "== E. the boundary, and what a refusal says"
plugin_dir "$PIN_OMNIGENT_VERSION"      # the plugin's Omnigent is current again, as in C
N="$(needed "${DEFAULT[@]}" service)"
check "$N" "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && ok "exactly what is needed ($N MiB free) passes" || no "exactly enough passes" "rc=$RC $OUT"
has "disk space: $N MiB free" && ok "...and says what it found" || no "a pass says the numbers" "$OUT"
check "$((N - 1))" "${DEFAULT[@]}" service
[ "$RC" -ne 0 ] && ok "one MiB less is a refusal" || no "one MiB short is refused" "rc=$RC $OUT"
for want in "not enough free disk space" "Nothing was changed" "free:   $((N - 1)) MiB" "needed: $N MiB" "PI_AGENT_MIN_FREE_MB" "GiB" "stays" "extra" "256 MiB to spare" "Free up space"; do
  has "$want" && ok "the message has: $want" || no "the message has: $want" "$OUT"
done
has "the most these steps need at one time (Pi Web" && ok "it names the step at the busiest moment (Pi Web, built next to the old one)" || no "it names the busiest step" "$OUT"

echo "== F. PI_AGENT_MIN_FREE_MB"
ENVX=(PI_AGENT_MIN_FREE_MB=0); check 1 "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && has "not checked" && ok "0 skips the check, and says so" || no "0 skips the check" "rc=$RC $OUT"
ENVX=(PI_AGENT_MIN_FREE_MB=5000); check 4000 "${DEFAULT[@]}" service
[ "$RC" -ne 0 ] && has "needed: 5000 MiB" && has "as PI_AGENT_MIN_FREE_MB says" && ok "a number replaces the estimate (4000 free, 5000 asked: refused)" || no "a number replaces the estimate" "rc=$RC $OUT"
has "stays" && no "...without the table, which no longer applies" "$OUT" || ok "...and without the table of steps, which does not apply then"
ENVX=(PI_AGENT_MIN_FREE_MB=3000); check 3000 "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && ok "...and passes when it is there (3000 free, 3000 asked)" || no "the asked-for number passes at the boundary" "rc=$RC $OUT"
ENVX=(PI_AGENT_MIN_FREE_MB=100); check 100 wire
[ "$RC" -eq 0 ] && ok "the number is compared as it is, whatever the list (100 asked, 100 free)" || no "a number for a small list" "rc=$RC $OUT"
for bad in abc -5 1.5 "5 000" 0x10; do
  ENVX=("PI_AGENT_MIN_FREE_MB=$bad"); check 99999 "${DEFAULT[@]}" service
  [ "$RC" -ne 0 ] && has "must be a whole number of MiB" && ok "'$bad' is refused as a setting, not guessed at" || no "'$bad' is refused" "rc=$RC $OUT"
done
ENVX=(PI_AGENT_MIN_FREE_MB=); check 99999 "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && has "disk space: " && ok "an empty value is the same as none" || no "empty is unset" "rc=$RC $OUT"
ENVX=()

echo "== G. when df cannot say"
ENVX=(FAKE_DF_FAIL=1); check 1 "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && has "cannot read the free disk space" && ok "df fails: a warning, and the install goes on (a check that cannot measure does not stop one)" || no "df failing does not stop the install" "rc=$RC $OUT"
ENVX=(FAKE_DF_JUNK=lots); check 1 "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && has "cannot read the free disk space" && ok "df answers nonsense: the same" || no "a nonsense answer does not stop the install" "rc=$RC $OUT"
ENVX=()

echo "== H. in install.sh"
RUNS=0; STARTED=0
run_install() {   # run_install MIB [ENV=VAL ...] -- ARG...
  local mib="$1"; shift; local envx=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do envx+=("$1"); shift; done; shift
  : > "$GUARD_LOG"
  OUT="$(env -i PATH="$GUARDED_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$PA" FAKE_DF_KIB="$((mib * 1024))" ${envx[@]+"${envx[@]}"} \
    bash "$HERE/install.sh" "$@" 2>&1)"
  RC=$?
  RUNS=$((RUNS + 1))
  if [ -s "$GUARD_LOG" ]; then
    STARTED=$((STARTED + 1))
    no "install.sh run $RUNS: no program of a stage was started" "a stage began although the check should have stopped the run first: $(head -3 "$GUARD_LOG" | tr '\n' ';')"
  fi
}
# The stand-ins are worth something only if the installer finds them first and they fail.
: > "$GUARD_LOG"
for tool in $GUARD_TOOLS; do
  env -i PATH="$GUARDED_PATH" HOME="$FAKE_HOME" "$tool" --probe > /dev/null 2>&1; rc=$?
  { [ "$rc" = 1 ] && grep -qx "called: $tool --probe" "$GUARD_LOG"; } || no "the stand-in for $tool is found first on the PATH, logs its call and fails" "rc=$rc log: $(tr '\n' ';' < "$GUARD_LOG")"
done
[ "$(wc -l < "$GUARD_LOG" | tr -d ' ')" = "$(printf '%s\n' $GUARD_TOOLS | wc -l | tr -d ' ')" ] \
  && ok "each program that a stage would start ($GUARD_TOOLS) is a stand-in that logs its call and fails, first on the PATH of this section" \
  || no "all stand-ins answer" "$(cat "$GUARD_LOG")"
rm -rf "$PA"
run_install 100 --
[ "$RC" -ne 0 ] && has "not enough free disk space" && ok "install.sh with no arguments and 100 MiB free refuses" || no "install.sh refuses a full disk" "rc=$RC $OUT"
[ ! -e "$PA" ] && ok "...before a single thing was created: PI_AGENT_HOME is not there, nor the Antigravity marker in it" || no "nothing is created by a refusal" "$(ls -la "$PA" 2>&1)"
has "^    Antigravity" && ok "a first install counts Antigravity (it is part of one unless asked otherwise)" || no "a first install counts Antigravity" "$OUT"
has "stage preflight" && no "no stage started" "$OUT" || ok "...and no stage started"
run_install 100 PI_AGENT_ANTIGRAVITY=skip --
[ "$RC" -ne 0 ] && ! has "^    Antigravity" && ok "PI_AGENT_ANTIGRAVITY=skip leaves it out of the count" || no "skip leaves Antigravity out of the count" "rc=$RC $OUT"
mkdir -p "$PA"; : > "$PA/.antigravity-default-pending"
run_install 100 PI_AGENT_ANTIGRAVITY=skip -- 
[ "$RC" -ne 0 ] && [ -f "$PA/.antigravity-default-pending" ] && ok "skip is applied after the check too: a refused run leaves an earlier run's marker where it was" \
  || no "a refusal removes nothing" "rc=$RC $(ls -A "$PA")"
rm -rf "$PA"
run_install 100 -- wire
[ "$RC" -ne 0 ] && has "not enough free disk space" && ok "a step list on the command line is checked too (./install.sh wire)" || no "an explicit list is checked" "rc=$RC $OUT"
run_install 100 PI_AGENT_MIN_FREE_MB=50 -- bogus-stage
[ "$RC" -ne 0 ] && has "disk space: 100 MiB free" && has "unknown stage: bogus-stage" && ok "a pass comes first and the stage loop follows (here: it stops at an unknown stage name)" || no "a pass is followed by the stage loop" "rc=$RC $OUT"
[ ! -e "$PA" ] && ok "...and that created nothing either" || no "nothing created" "$(ls -la "$PA" 2>&1)"
run_install 100 -- bogus-stage
[ "$RC" -ne 0 ] && has "unknown stage: bogus-stage" && ! has "not enough free" && ok "a list with nothing to count is not stopped by the check" || no "an uncounted list is not stopped" "rc=$RC $OUT"
[ "$STARTED" = 0 ] && ok "in none of the $RUNS runs of install.sh above did a stage start a program (no stand-in was ever called)" || no "no stage started in any run" "$STARTED of $RUNS runs called a stand-in"

echo "== I. what it is written in"
section="$(sed -n '/^# -* disk space ---/,$p' "$HERE/lib/common.sh")"
[ -n "$section" ] || no "found the disk space section of lib/common.sh" ""
bad="$(printf '%s\n' "$section" | grep -n -E 'mapfile|readarray|declare -A|local -A|\$\{[A-Za-z_]+(,,|\^\^)\}|\|&|&>>|coproc|\[\[' || true)"
[ -z "$bad" ] && ok "the section is bash 3.2 (macOS) clean: no mapfile, associative arrays, case changes, |&, [[ ]]" || no "bash 3.2 clean" "$bad"
grep -q 'pa_check_disk "${stages\[@\]}"' "$HERE/install.sh" && ok "main() calls the check with the stage list it is about to run" || no "main() calls pa_check_disk" ""
pos_check="$(grep -n 'pa_check_disk "${stages\[@\]}"' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_mark="$(grep -n ': > "\$pending"' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_unmark="$(grep -n 'rm -f "\$pending"; fi' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_loop="$(grep -n 'for s in "\${stages\[@\]}"; do' "$HERE/install.sh" | head -1 | cut -d: -f1)"
[ "$pos_check" -lt "$pos_mark" ] && [ "$pos_mark" -lt "$pos_unmark" ] && [ "$pos_unmark" -lt "$pos_loop" ] \
  && ok "the check comes before the Antigravity marker is written or removed, and all three before the first stage" \
  || no "order: check, marker, stages" "lines $pos_check $pos_mark $pos_unmark $pos_loop"

echo "== J. an update over 0.2.18: the room the plugin wants comes after what the steps before it leave"
# What 0.2.18 leaves: the steps there, the venv of the omnigent stage and the plugin's own Omnigent both at 0.16.0.
# The review of 0.2.19 measured the band: with 2059 to 2321 MiB free the check passed, the steps left about 1298 MiB
# on the disk, and the plugin then found less than 1 GiB free and deferred the replacement (OMNIGENT_UPGRADE_PENDING, low-disk).
# The plugin that was vendored after that review asks for more than its 1 GiB floor: the old copy and a new one as well
# (565 + 600 + 1024 = 2189 MiB free when it starts), so that the room the check counts is that.
rm -rf "$PA"
mkdir -p "$PA/node/bin" "$PA/plugins/pi-omnigent-plugin" "$PA/piweb/lib/node_modules/@agegr/pi-web" "$PA/clis/claude/node_modules/.bin" \
  "$PA/shared-runtime" "$PA/paseo-runtime" "$PA/omnigent/venv/bin" "$PA/bin" "$PA/clis/antigravity"
for f in node/bin/node clis/claude/node_modules/.bin/claude omnigent/venv/bin/python bin/pi-agent; do : > "$PA/$f"; chmod 755 "$PA/$f"; done
ln -s v1 "$PA/clis/antigravity/current"
venv_release() { rm -rf "$PA/omnigent/venv/lib"; mkdir -p "$PA/omnigent/venv/lib/python3.12/site-packages/omnigent-$1.dist-info"; }
venv_release 0.16.0; plugin_dir 0.16.0
need U "${DEFAULT[@]}" service
before=$(( $(stays_sum) - $(row_of 'replaced by the plugin' | cut -d' ' -f1) ))
[ "$U" = "$((before + 2189 + 256))" ] && ok "the need is what the steps before the plugin leave ($before), the 2189 MiB it wants free and 256 to spare: $U MiB" \
  || no "the need of an update is the steps before the plugin, its room and the margin" "$before + 2189 + 256 = $((before + 2189 + 256)), asked for $U"
has "the most these steps need at one time (the room the plugin wants: old copy, new copy, 1 GiB free)" && ok "...and the refusal names that as the busiest moment" || no "the refusal names the plugin's room" "$OUT"
[ "$(row_of 'the Omnigent venv and the wheel cache (another release)')" = "340 0" ] && ok "the omnigent stage over a venv of another release leaves the wheels that the cache lacks (325) and the venv's growth (15): 340, not the 50 of a re-run" \
  || no "the omnigent row of another release" "$(row_of 'the Omnigent venv')"
# 2059 to 2321 passed before the plugin's gate was counted at all, 2868 under the plan that counted only its 1 GiB floor, and
# from 2868 up to 3776 (= 1588 + 2189 - 1) the plugin would have found less than the room it wants and deferred the replacement.
for free in 2059 2321 2868 3776 "$((U - 1))"; do
  check "$free" "${DEFAULT[@]}" service
  [ "$RC" -ne 0 ] && ok "$free MiB free is refused (an earlier plan let it pass, and the plugin would have deferred the replacement)" || no "$free MiB free is refused" "rc=$RC $OUT"
done
check "$U" "${DEFAULT[@]}" service
[ "$RC" -eq 0 ] && ok "$U MiB free passes: after the steps $((U - before - 256 + 0)) MiB or more are free, which is what the plugin asks for" || no "exactly enough passes" "rc=$RC $OUT"
[ "$((U - 256 - before))" -ge 2189 ] && ok "...at that boundary the free space left for the plugin (free minus what the steps leave, without the margin) is $((U - 256 - before)) MiB, not under the 2189 it wants" || no "the plugin's room is met at the boundary" "$((U - 256 - before))"
ENVX=(PI_AGENT_PIWEB_ARTIFACT=/x/pi-web-linux-x64.tar.gz); need UART "${DEFAULT[@]}" service; ENVX=()
[ "$UART" -lt "$U" ] && [ "$UART" -ge 3500 ] && ok "with a prebuilt Pi Web the steps leave less ($UART MiB): the same room, on less" || no "a prebuilt Pi Web is a smaller update" "$UART vs $U"
venv_release "$PIN_OMNIGENT_VERSION"; plugin_dir "$PIN_OMNIGENT_VERSION"
need UCUR "${DEFAULT[@]}" service
[ -z "$(row_of 'the room the plugin wants')" ] && [ "$UCUR" -lt "$U" ] && ok "every Omnigent already at the pinned release: no room row, and the busiest moment is Pi Web's again ($UCUR MiB)" || no "no room row when nothing is replaced" "$UCUR vs $U, $(row_of 'the room the plugin wants')"

echo "== K. a blank in the install root: only the stage that cannot work there is refused, with its cause, before anything is changed"
# What a blank means (lib/common.sh pa_check_install_root, docs/OPERATIONS-GOTCHAS.md section 27): uv splits `--constraints <file>`
# (and -c, UV_CONSTRAINT) at blanks, and the plugin's guard refuses the launcher that uv writes in such a folder, so the Omnigent
# that the plugin installs for itself cannot run there. Every other stage can (tests/omnigent-fresh-install.sh section D runs
# fetch, wire and service over a root with a blank). 0.2.19 first refused every run, and a person who never uses Omnigent could
# not update at all.
root_check() {   # root_check HOME DATA STAGE... : pa_check_install_root for these stages, with no optional stage; DATA may be empty (not set). Sets OUT and RC.
  local home="$1" data="$2"; shift 2
  OUT="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$home" ${data:+PI_AGENT_DATA_DIR="$data"} \
    bash -c 'set -euo pipefail; . "$1/lib/common.sh"; shift; pa_check_install_root "" "$@"' _ "$HERE" "$@" 2>&1)"
  RC=$?
}
FULL=(preflight node fetch piweb clis shared paseo omnigent wire service)
NOOMNI=(preflight node fetch piweb clis shared paseo wire service)
for root in "$WORK/plain/pi-agent" "$WORK/somebody's-home/pi-agent" "$WORK/測試-ünï/pi-agent" "$WORK/a-b_c.d/pi-agent"; do
  root_check "$root" "" "${FULL[@]}"
  [ "$RC" -eq 0 ] && [ -z "$OUT" ] && ok "a root without a blank passes every stage, and says nothing: ${root#"$WORK"/}" || no "a root without a blank passes: ${root#"$WORK"/}" "rc=$RC $OUT"
done
root_check "$WORK/plain/pi-agent" "$WORK/plain/data" "${FULL[@]}"
[ "$RC" -eq 0 ] && [ -z "$OUT" ] && ok "...and so does a data directory without a blank" || no "a data directory without a blank passes" "rc=$RC $OUT"
tab="$(printf '\t')"; nl="$(printf 'a\nb')"; nl="${nl#a}"; nl="${nl%b}"
for what in "a space|$WORK/with blank/pi-agent" "a space at the end|$WORK/pi-agent " "a tab|$WORK/with${tab}tab/pi-agent"; do
  label="${what%%|*}"; root="${what#*|}"
  root_check "$root" "" "${NOOMNI[@]}"
  [ "$RC" -eq 0 ] && has "WARN" && has "the install location has a blank" && has "PI_AGENT_HOME is '" && has "Nothing in this run needs a path without one" \
    && ok "a root with $label, and a run without omnigent: it goes on, with a warning that names the path" || no "a root with $label, no omnigent: warned, not refused" "rc=$RC $OUT"
done
root_check "$WORK/with blank/pi-agent" "" "${NOOMNI[@]}"
has "Omnigent does: it cannot be set up or run from such a folder" && has "the stage omnigent is refused there" && has "docs/OPERATIONS-GOTCHAS.md section 27" && ok "...the warning says what does not work (Omnigent) and where it is written down" || no "the warning says what does not work" "$OUT"
bad=""
for stage in preflight node fetch piweb clis shared paseo wire service antigravity; do
  root_check "$WORK/with blank/pi-agent" "" "$stage"
  [ "$RC" -eq 0 ] || bad="$bad $stage(rc=$RC)"
done
[ -z "$bad" ] && ok "every stage but omnigent, alone, goes on over a root with a blank (preflight node fetch piweb clis shared paseo wire service antigravity)" || no "every stage but omnigent goes on" "refused:$bad"
root_check "$WORK/with blank/pi-agent" "" "${FULL[@]}"
[ "$RC" -ne 0 ] && has "stage omnigent cannot run in this install location" && has "PI_AGENT_HOME is '$WORK/with blank/pi-agent'" \
  && ok "a list with omnigent over a root with a blank is refused, and the refusal names the stage and the path" || no "a list with omnigent is refused" "rc=$RC $OUT"
has "Nothing was changed" && ok "...says that nothing was changed" || no "the refusal says that nothing was changed" "$OUT"
has "uv splits the path of the constraints file" && has "unsupported-python-console-script" && has "docs/OPERATIONS-GOTCHAS.md section 27" && ok "...why (uv, and the plugin's guard), and where it is written down" || no "the refusal says why" "$OUT"
has "Every other stage works in such a folder" && has "^    ./install.sh preflight node fetch piweb clis shared paseo wire service\$" \
  && ok "...that the rest keeps working, and the same run without omnigent, as a command" || no "the refusal gives the run without omnigent" "$OUT"
has "use a path without a blank: PI_AGENT_HOME=/a/folder/without/blanks ./install.sh" && ok "...and how to have Omnigent as well" || no "the refusal says how to have Omnigent" "$OUT"
grep -q '^## 27\. ' "$HERE/docs/OPERATIONS-GOTCHAS.md" && grep -q 'a root with a blank' "$HERE/docs/OPERATIONS-GOTCHAS.md" \
  && ok "section 27 of docs/OPERATIONS-GOTCHAS.md exists and names this rule" || no "section 27 names the rule" "$(grep -n '^## 27' "$HERE/docs/OPERATIONS-GOTCHAS.md")"
root_check "$WORK/with blank/pi-agent" "" omnigent
[ "$RC" -ne 0 ] && has "This run has no other stage" && ! has "^    ./install.sh" && ok "omnigent alone: refused, and it says that there is no other stage to run" || no "omnigent alone" "rc=$RC $OUT"
root_check "$WORK/with blank/pi-agent" "" wire omnigent
[ "$RC" -ne 0 ] && has "^    ./install.sh wire\$" && ok "the run without omnigent is the list as it was written, less that stage (wire omnigent: ./install.sh wire)" || no "the run without omnigent" "rc=$RC $OUT"
# The stage that the run added by itself (the automatic Antigravity of a new installation) is not in the list that is suggested: named
# on a command line a stage is required, and in the run it was optional.
OUT="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$WORK/with blank/pi-agent" bash -c 'set -euo pipefail; . "$1/lib/common.sh"; shift; pa_check_install_root antigravity "$@"' _ "$HERE" preflight omnigent wire antigravity service 2>&1)" && RC=0 || RC=$?
[ "$RC" -ne 0 ] && has "^    ./install.sh preflight wire service\$" && has "antigravity, which this run would have added by itself, is not in that list: ./install.sh antigravity installs it" \
  && ok "an optional stage is left out of the suggested list, and the refusal says how to get it" || no "the optional stage is left out of the suggestion" "rc=$RC $OUT"
OUT="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$WORK/with blank/pi-agent" bash -c 'set -euo pipefail; . "$1/lib/common.sh"; shift; pa_check_install_root "" "$@"' _ "$HERE" preflight omnigent wire antigravity service 2>&1)" && RC=0 || RC=$?
[ "$RC" -ne 0 ] && has "^    ./install.sh preflight wire antigravity service\$" && ! has "would have added by itself" \
  && ok "...and one that was asked for (PI_AGENT_ANTIGRAVITY=install, or named on the command line) stays in it" || no "a stage that was asked for stays in the suggestion" "rc=$RC $OUT"
root_check "$WORK/plain/pi-agent" "$WORK/other data" "${FULL[@]}"
[ "$RC" -ne 0 ] && has "PI_AGENT_DATA_DIR is '$WORK/other data'" && ! has "PI_AGENT_HOME is" && ok "a data directory with a blank is refused for omnigent too, and only it is named" || no "a data directory with a blank is refused" "rc=$RC $OUT"
root_check "$WORK/plain/pi-agent" "$WORK/other data" "${NOOMNI[@]}"
[ "$RC" -eq 0 ] && has "PI_AGENT_DATA_DIR is '$WORK/other data'" && ! has "PI_AGENT_HOME is" && ok "...and warned about, not refused, for the other stages" || no "a data directory with a blank, no omnigent" "rc=$RC $OUT"
root_check "$WORK/with blank/pi-agent" "$WORK/other data" "${FULL[@]}"
[ "$RC" -ne 0 ] && has "PI_AGENT_HOME is '$WORK/with blank/pi-agent', and PI_AGENT_DATA_DIR is '$WORK/other data'" && ok "both with a blank: both are named, in one refusal" || no "both are named" "rc=$RC $OUT"
# The data directory that is not set is the one inside the root, so it is not asked about separately.
root_check "$WORK/plain/pi-agent" "" "${FULL[@]}"
[ "$RC" -eq 0 ] && [ -z "$OUT" ] && ok "a data directory that is set to nothing is not a blank" || no "an empty PI_AGENT_DATA_DIR" "rc=$RC $OUT"
for what in "the root|$WORK/with${nl}break/pi-agent|" "the data directory|$WORK/plain/pi-agent|$WORK/data${nl}x"; do
  label="${what%%|*}"; rest="${what#*|}"; root="${rest%%|*}"; data="${rest#*|}"
  bad=""
  for stages in "wire" "omnigent" "${FULL[*]}"; do
    # shellcheck disable=SC2086
    root_check "$root" "$data" $stages
    { [ "$RC" -ne 0 ] && has "has a line break in its path" && has "Nothing was changed"; } || bad="$bad [$stages: rc=$RC]"
  done
  [ -z "$bad" ] && ok "a line break in $label is refused for every list of stages, wire alone included" || no "a line break in $label is refused" "$bad"
done

# The unit files of the service stage: a path with a blank is quoted, one without is written as it always was.
unit_check() {   # unit_check FUNCTION ARG... : the output of lib/common.sh's function, exactly
  env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" bash -c 'set -euo pipefail; . "$1/lib/common.sh"; shift; "$@"' _ "$HERE" "$@"
}
[ "$(unit_check pa_unit_exec /a/b/pi-web-start.sh)" = "/a/b/pi-web-start.sh" ] && [ "$(unit_check pa_unit_env PI_AGENT_HOME /a/b)" = "PI_AGENT_HOME=/a/b" ] \
  && ok "a path without a blank is written into a unit file as it always was (no quotes)" || no "unit words without a blank" "$(unit_check pa_unit_exec /a/b) $(unit_check pa_unit_env PI_AGENT_HOME /a/b)"
[ "$(unit_check pa_unit_exec '/a b/c')" = '"/a b/c"' ] && [ "$(unit_check pa_unit_env PI_AGENT_HOME '/a b/c')" = '"PI_AGENT_HOME=/a b/c"' ] \
  && ok "a path with a space is quoted: ExecStart=\"/a b/c\" and Environment=\"PI_AGENT_HOME=/a b/c\"" || no "unit words with a space" "$(unit_check pa_unit_exec '/a b/c') $(unit_check pa_unit_env PI_AGENT_HOME '/a b/c')"
[ "$(unit_check pa_unit_exec "/a${tab}b/c")" = "\"/a${tab}b/c\"" ] && ok "...and a path with a tab" || no "a unit word with a tab" "$(unit_check pa_unit_exec "/a${tab}b/c")"
[ "$(unit_check pa_unit_exec '/a b/c"d\e%f$g')" = '"/a b/c\"d\\e%%f$$g"' ] && [ "$(unit_check pa_unit_env PI_AGENT_HOME '/a b/c"d\e%f$g')" = '"PI_AGENT_HOME=/a b/c\"d\\e%%f$g"' ] \
  && ok "...with the characters that quotes do not protect written the way systemd reads them (a backslash, a quote, % doubled, and in ExecStart= $ doubled)" \
  || no "unit words with characters that systemd reads" "$(unit_check pa_unit_exec '/a b/c"d\e%f$g') $(unit_check pa_unit_env PI_AGENT_HOME '/a b/c"d\e%f$g')"

# In install.sh: the list that is about to run is looked at, whatever the disk says, and nothing is created by a refusal.
rm -rf "$PA" "$WORK/with blank"
BLANK="$WORK/with blank/pi-agent"
run_install 100000 "PI_AGENT_HOME=$BLANK" --
[ "$RC" -ne 0 ] && has "stage omnigent cannot run in this install location" && has "PI_AGENT_HOME is '$BLANK'" && ok "install.sh with no arguments over a root with a blank, and plenty of disk: refused for its stage omnigent" || no "install.sh refuses the default list over a root with a blank" "rc=$RC $OUT"
has "^    ./install.sh preflight node fetch piweb clis shared paseo wire service\$" && has "antigravity, which this run would have added by itself, is not in that list" \
  && ok "...with the list that this run was about to run, less omnigent and less the Antigravity that a new installation adds by itself (it is optional there)" || no "the default list less omnigent" "$OUT"
[ ! -e "$WORK/with blank" ] && ok "...before a single thing was created: no root, no marker" || no "nothing is created by the refusal" "$(ls -laR "$WORK/with blank" 2>&1 | head -5)"
has "stage preflight" && no "no stage started" "$OUT" || ok "...and no stage started"
run_install 100000 "PI_AGENT_HOME=$BLANK" PI_AGENT_ANTIGRAVITY=skip --
[ "$RC" -ne 0 ] && has "^    ./install.sh preflight node fetch piweb clis shared paseo wire service\$" && ! has "would have added by itself" && ok "with PI_AGENT_ANTIGRAVITY=skip the list it gives has no Antigravity, and no sentence about it" || no "the list it gives follows PI_AGENT_ANTIGRAVITY" "rc=$RC $OUT"
run_install 100000 "PI_AGENT_HOME=$BLANK" PI_AGENT_ANTIGRAVITY=install --
[ "$RC" -ne 0 ] && has "^    ./install.sh preflight node fetch piweb clis shared paseo wire antigravity service\$" && ! has "would have added by itself" && ok "with PI_AGENT_ANTIGRAVITY=install it is in the list: it was asked for, so it is required" || no "PI_AGENT_ANTIGRAVITY=install stays in the list" "rc=$RC $OUT"
run_install 100 "PI_AGENT_HOME=$BLANK" --
[ "$RC" -ne 0 ] && has "stage omnigent cannot run in this install location" && ! has "not enough free disk space" && ok "with too little disk as well, the blank is what it says: that check comes first" || no "the root check comes before the disk check" "rc=$RC $OUT"
run_install 100000 "PI_AGENT_HOME=$BLANK" PI_AGENT_MIN_FREE_MB=0 -- omnigent
[ "$RC" -ne 0 ] && has "stage omnigent cannot run in this install location" && has "This run has no other stage" && ok "an explicit ./install.sh omnigent is refused, and PI_AGENT_MIN_FREE_MB=0 (no disk check) does not skip that" || no "an explicit omnigent is refused" "rc=$RC $OUT"
run_install 100000 "PI_AGENT_HOME=$BLANK" -- bogus-stage wire
[ "$RC" -ne 0 ] && has "WARN" && has "the install location has a blank" && has "unknown stage: bogus-stage" && ! has "cannot run in this install location" && ok "a list without omnigent is let through (here it stops at an unknown stage name), with the warning" || no "a list without omnigent goes on" "rc=$RC $OUT"
[ ! -e "$WORK/with blank" ] && ok "...and that created nothing either" || no "nothing created" "$(ls -laR "$WORK/with blank" 2>&1 | head -5)"
run_install 100000 "PI_AGENT_DATA_DIR=$WORK/other data" --
[ "$RC" -ne 0 ] && has "PI_AGENT_DATA_DIR is '$WORK/other data'" && [ ! -e "$PA" ] && ok "a data directory with a blank is refused by install.sh for omnigent as well, with nothing created" || no "install.sh refuses a data directory with a blank" "rc=$RC $OUT"
run_install 100 PI_AGENT_MIN_FREE_MB=50 -- bogus-stage
[ "$RC" -ne 0 ] && has "unknown stage: bogus-stage" && ! has "has a blank" && ok "a root without a blank goes on to the disk check and the stages as before" || no "a root without a blank is not stopped" "rc=$RC $OUT"
[ "$STARTED" = 0 ] && ok "in none of the $RUNS runs of install.sh above and here did a stage start a program (no stand-in was ever called)" || no "no stage started in any run" "$STARTED of $RUNS runs called a stand-in"
pos_main="$(grep -n '^main() {' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_root="$(grep -n '^  pa_check_install_root "$optional" "${stages\[@\]}"$' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_setting="$(grep -n 'PI_AGENT_ANTIGRAVITY must be auto, install, or skip' "$HERE/install.sh" | head -1 | cut -d: -f1)"
pos_list="$(grep -n '^    stages+=(service)$' "$HERE/install.sh" | head -1 | cut -d: -f1)"
[ "$(grep -c 'pa_check_install_root "' "$HERE/install.sh")" = 1 ] && [ -n "$pos_root" ] && [ "$pos_main" -lt "$pos_list" ] && [ "$pos_list" -lt "$pos_root" ] && [ "$pos_root" -lt "$pos_check" ] && [ "$pos_root" -lt "$pos_mark" ] \
  && ok "main() asks once, for the list it is about to run: after the list is made, before the disk check and before the Antigravity marker (install.sh lines $pos_main, $pos_list, $pos_root, $pos_check, $pos_mark)" \
  || no "order in main(): the list, the root check, the disk check, the marker" "lines main=$pos_main list=$pos_list root=$pos_root disk=$pos_check marker=$pos_mark setting=$pos_setting"
funcs="$(sed -n '/^pa_check_install_root() {/,/^}/p;/^pa_unit_exec() {/,/^}/p;/^pa_unit_env() {/,/^}/p' "$HERE/lib/common.sh")"
[ -n "$funcs" ] || no "found pa_check_install_root and the unit functions in lib/common.sh" ""
bad="$(printf '%s\n' "$funcs" | grep -n -E 'mapfile|readarray|declare -A|local -A|\$\{[A-Za-z_]+(,,|\^\^)\}|\$\{!|\|&|&>>|coproc|\[\[ ' || true)"
[ -z "$bad" ] && ok "the three functions are bash 3.2 (macOS) clean: no mapfile, associative arrays, case changes, indirect expansion, |&, [[ ]]" || no "bash 3.2 clean" "$bad"
# Under the macOS bash, where there is one (the CI runs this file there as well).
if [ -x /bin/bash ] && [ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" = 3 ]; then
  out="$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" PI_AGENT_HOME="$WORK/with blank/pi-agent" /bin/bash -c 'set -euo pipefail; . "$1/lib/common.sh"; pa_check_install_root "" preflight omnigent wire' _ "$HERE" 2>&1)" && rc=0 || rc=$?
  [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'stage omnigent cannot run in this install location' && printf '%s' "$out" | grep -q '^    ./install.sh preflight wire$' && ok "bash 3.2 itself refuses omnigent over a root with a blank, and names the rest" || no "bash 3.2 refuses omnigent over a root with a blank" "rc=$rc $out"
  [ "$(env -i PATH="$SAFE_PATH" HOME="$FAKE_HOME" /bin/bash -c '. "$1/lib/common.sh"; pa_unit_exec "/a b/c"' _ "$HERE")" = '"/a b/c"' ] && ok "...and quotes a unit path" || no "bash 3.2 quotes a unit path" ""
fi

printf '\ndisk-preflight: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
