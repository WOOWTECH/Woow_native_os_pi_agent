#!/bin/bash
# What an install says, at its very end, about an Omnigent upgrade that the plugin has not done.
#
# Why this exists. 0.2.19 moves the Omnigent that the plugin manages from 0.16.0 to 0.23.0, and the plugin does it
# itself, the next time Pi Web starts. It does not when the disk has less than 1 GiB free or when a process still
# runs from the old one; then the old Omnigent keeps serving, and the only trace was a line in `pi-omnigent status`
# and a warning in `pi-agent doctor`, which nobody reads after an install that said "done". install.sh now reads
# `pi-omnigent status` at the end (report_omnigent_upgrade) and says it plainly: which release is still there,
# which is expected, the reason the plugin recorded when it has one, and the command that does it by hand.
#   A  the function, against answers of `pi-omnigent status` written by hand: what it says, what it leaves out
#   B  main(): it is the last thing an install does, and only for runs that can have changed the plugin
#   C  the REAL plugin (the pinned package), over a stand-in Omnigent 0.16.0 that it manages: its own answer
#      to `status` is what the function has to understand, before and after the plugin has recorded a reason. The plugin
#      makes an issue of its own when it has stored none (issue.derived), writes its sentence in three languages
#      (hints; `message` is Traditional Chinese) and names the reason of its last attempt in upgrade.reason
#      (low-disk, in-use, download-failed, ...) with the command that finishes it (upgrade.command).
#
#   tests/omnigent-upgrade-report.sh
#
# Hermetic: temp directories, the pinned plugin package (verified against lib/pins.sh), the node of the install or on
# PATH. Nothing is downloaded and nothing outside the temp directory is touched.
#
# Environment (optional):
#   PA_TEST_NODE          node to use (default: node on PATH, else the install's scoped node)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no()  { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
die() { printf 'omnigent upgrade report tests: %s\n' "$*" >&2; exit 2; }
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
INSTALL_HOME="${PI_AGENT_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}"
unset PI_AGENT_HOME PI_AGENT_DATA_DIR PI_AGENT_SESSION_HOME PI_OMNIGENT_UV_CONSTRAINTS PI_OMNIGENT_STATE_DIR PI_OMNIGENT_BIN
NODE="${PA_TEST_NODE:-$(command -v node || true)}"
[ -x "$NODE" ] || NODE="$INSTALL_HOME/node/bin/node"
[ -x "$NODE" ] || die "no node found (set PA_TEST_NODE)"

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-report.XXXXXX")" || die "cannot create a work directory"
W="$(cd "$W" && pwd -P)"
trap 'rm -rf "${W:?}"' EXIT
PA="$W/pa"; mkdir -p "$PA/bin" "$PA/node/bin" "$W/home"
ln -s "$NODE" "$PA/node/bin/node"

# run FUNCTION-OR-MAIN...: the pieces of install.sh, under the install root PA, with no real stage behind main
# The system is a Linux unless PA_TEST_OS says otherwise: what the report says on a Mac must not depend on the one that runs this.
run() {   # run SCRIPT : bash with install.sh sourced; prints what the install logs (stderr), without colours
  env -i HOME="$W/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin PI_AGENT_HOME="$PA" PI_AGENT_MIN_FREE_MB=0 ${PA_ENVX[@]+"${PA_ENVX[@]}"} \
    /bin/bash -c 'set -euo pipefail; source "$1/install.sh"; pa_os() { echo "${PA_TEST_OS:-linux}"; }; shift; eval "$1"' _ "$HERE" "$1" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
}
PA_ENVX=()
# canned STATUS-JSON : a pi-omnigent that answers `status` with that text and nothing else
canned() { printf '#!/bin/sh\n[ "$1" = status ] && cat <<'"'"'JSON'"'"'\n%s\nJSON\n' "$1" > "$PA/bin/pi-omnigent"; chmod 755 "$PA/bin/pi-omnigent"; }
BIN="$PA/bin/pi-omnigent"

echo "== A. the function, against answers of pi-omnigent status"
canned '{"phase":"new","omnigentVersion":"0.16.0","upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","action":"repair","from":"0.16.0","to":"0.23.0"}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"Omnigent 0.16.0 is still installed here, and this release expects 0.23.0 (OMNIGENT_UPGRADE_PENDING)."*) ok "a pending upgrade: names both releases and the code" ;; *) no "names both releases" "$out" ;; esac
case "$out" in *"has not tried yet"*"next time Pi Web starts"*) ok "...says that the plugin has not tried yet, when it records no reason, and when it will" ;; *) no "says it has not tried" "$out" ;; esac
case "$out" in *"$BIN repair --update"*) ok "...and gives the command that does it by hand, with the path of this install" ;; *) no "gives the command" "$out" ;; esac
n="$(printf '%s\n' "$out" | grep -c 'WARN')"
[ "$n" = 3 ] && ok "...in three lines, each a warning (yellow, on stderr)" || no "three warning lines" "$n: $out"
case "$out" in *"On a Mac"*) no "on a Linux the report says nothing about stopping a host by hand" "$out" ;; *) ok "...and on a Linux nothing about a Mac" ;; esac
# On a Mac the host that the plugin of 0.2.18 started has a receipt without a start time (a Mac has no /proc), and the plugin of
# this release stops only a host that it can prove is its own, so `repair --update` refuses (OMNIGENT_UPGRADE_PENDING, reason
# quit-by-hand, which the plugin makes of the adapter's HOST_PROCESS_MISMATCH on a Mac) and changes nothing: the report says to
# stop the host by hand first, with the install's own paths.
PA_ENVX=(PA_TEST_OS=macos)
out="$(run report_omnigent_upgrade)"
n="$(printf '%s\n' "$out" | grep -c 'WARN')"
[ "$n" = 4 ] && ok "on a Mac the same three lines and a fourth, each a warning" || no "four warning lines on a Mac" "$n: $out"
case "$out" in *"On a Mac a host that the plugin of 0.2.18 started cannot be proven to be the plugin's own (its receipt has no start time, because a Mac has no /proc), so the command above refuses to stop it (it answers OMNIGENT_UPGRADE_PENDING with the reason quit-by-hand) and changes nothing: stop the host by hand first, with HOME=\"$PA/home\" OMNIGENT_CONFIG_HOME=\"$PA/home/.omnigent\" \"$PA/data/omnigent-plugin/uv/tools/omnigent/bin/omnigent\" host stop, and then run the command above (docs/OPERATIONS-GOTCHAS.md section 28, \"The one restart\", Mac)."*)
  ok "...naming why the command alone does not stop it (quit-by-hand), the host stop of this install (HOME, OMNIGENT_CONFIG_HOME and the Omnigent of the plugin's own folder), the command above and where it is written" ;;
  *) no "the line for a Mac" "$out" ;; esac
case "$out" in *"$BIN repair --update"*"On a Mac"*) ok "...after the command it refers to" ;; *) no "the Mac line comes after the command" "$out" ;; esac
PA_ENVX=(PA_TEST_OS=macos PI_AGENT_DATA_DIR="$W/data-elsewhere")
out="$(run report_omnigent_upgrade)"
case "$out" in *"\"$W/data-elsewhere/omnigent-plugin/uv/tools/omnigent/bin/omnigent\" host stop"*) ok "...and where PI_AGENT_DATA_DIR puts the plugin's folder, that one" ;; *) no "the Mac line follows PI_AGENT_DATA_DIR" "$out" ;; esac
canned '{"phase":"ready","omnigentVersion":"0.23.0"}'
PA_ENVX=(PA_TEST_OS=macos)
out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
[ "$out" = "rc=0" ] && ok "...and nothing is said on a Mac when nothing is pending" || no "a Mac with nothing pending says nothing" "$out"
PA_ENVX=()
canned '{"phase":"new","omnigentVersion":"0.16.0","upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","action":"repair","from":"0.16.0","to":"0.23.0"}}'

canned '{"phase":"needs-login","upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","from":"0.16.0","to":"0.23.0"},"issue":{"code":"OMNIGENT_UPGRADE_PENDING","message":"Omnigent 0.16.0 was not replaced because the disk has less than 1 GiB free (OMNIGENT_UPGRADE_PENDING). Free some space, then retry."}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"The plugin said why it has not replaced it: Omnigent 0.16.0 was not replaced because the disk has less than 1 GiB free"*"Free some space, then retry."*) ok "with a reason recorded by the plugin: the reason, in the plugin's own words" ;; *) no "prints the recorded reason" "$out" ;; esac
case "$out" in *"has not tried yet"*) no "...and not that it has not tried" "$out" ;; *) ok "...and not that it has not tried" ;; esac

canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","from":"0.16.0","to":"0.23.0"},"issue":{"code":"DEPENDENCIES_MISSING","message":"another problem"}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"another problem"*) no "an issue of another code is not the reason" "$out" ;; *"has not tried yet"*) ok "an issue of another code is not taken for the reason" ;; *) no "another code" "$out" ;; esac

# The plugin that replaces without losing the old copy (0.3.45 as vendored since the second candidate) makes an issue of its own
# when it has stored none, marks it derived, and writes every sentence in English, Traditional and Simplified Chinese.
canned '{"phase":"new","upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","message":"目前安裝的 Omnigent 是 0.16.0","hints":{"en":"Omnigent 0.16.0 is installed, but this plugin expects 0.23.0.","zh-TW":"x","zh-CN":"y"},"action":"repair","from":"0.16.0","to":"0.23.0","command":"pi-omnigent repair --update"},"issue":{"code":"OMNIGENT_UPGRADE_PENDING","message":"目前安裝的 Omnigent 是 0.16.0","hints":{"en":"Omnigent 0.16.0 is installed, but this plugin expects 0.23.0."},"derived":true}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"has not tried yet"*) ok "the plugin's own notice (a derived issue, no reason) is not taken for a reason: it has not tried yet" ;; *) no "a derived issue is not a reason" "$out" ;; esac
case "$out" in *"目前安裝"*|*"but this plugin expects"*) no "...and its generic sentence is not printed as if it were the reason" "$out" ;; *) ok "...and its generic sentence is not printed as if it were the reason" ;; esac
canned '{"phase":"new","upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","message":"Omnigent 0.16.0 仍在運作中。尚未換成 0.23.0","hints":{"en":"Omnigent 0.16.0 is still installed and working. 0.23.0 was not installed: 1.4 GiB free where the plugin keeps it, about 2.1 GiB needed. Free some space, then run pi-omnigent repair --update.","zh-TW":"Omnigent 0.16.0 仍在運作中。","zh-CN":"x"},"action":"repair","from":"0.16.0","to":"0.23.0","reason":"low-disk","command":"pi-omnigent repair --update","free":1500000000,"needed":2300000000},"issue":{"code":"OMNIGENT_UPGRADE_PENDING","message":"Omnigent 0.16.0 仍在運作中。尚未換成 0.23.0","derived":true}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"The plugin said why it has not replaced it: Omnigent 0.16.0 is still installed and working. 0.23.0 was not installed: 1.4 GiB free"*) ok "a reason of the plugin's own (upgrade.reason, in a derived issue): its English sentence is printed" ;; *) no "the reason in upgrade.reason is printed in English" "$out" ;; esac
case "$out" in *"has not tried yet"*|*"仍在運作中"*) no "...not 'has not tried yet', not the Chinese one" "$out" ;; *) ok "...not that it has not tried, and not the Chinese sentence" ;; esac
case "$out" in *"$BIN repair --update"*) ok "...and the command is repair --update" ;; *) no "the command" "$out" ;; esac
canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","message":"x","hints":{"en":"Omnigent could not be put back automatically after a failed replacement (the old copy could not be put back (EBUSY)). The old copy is kept; run pi-omnigent repair, which restores it."},"from":"0.16.0","to":"0.23.0","reason":"rollback-failed","command":"pi-omnigent repair"}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"$BIN repair"*) ;; *) no "rollback-failed: the command is repair" "$out" ;; esac
case "$out" in *"$BIN repair --update"*) no "rollback-failed: the command is repair, not repair --update" "$out" ;; *"$BIN repair"*) ok "after a replacement that could not be undone the plugin names pi-omnigent repair, and so does the report" ;; esac
canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","message":"x","hints":{"en":"The plugin'"'"'s own copy of Omnigent 0.23.0 is damaged (its core metadata is missing), and its conversation-history protection cannot be verified until it is reinstalled. It is reinstalled at the next start of Pi Web when nothing runs from it, or now with pi-omnigent repair --update."},"from":"0.23.0","to":"0.23.0","damage":"missing-core-distribution","command":"pi-omnigent repair --update"}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"The Omnigent installed here (0.23.0) is damaged, and the plugin has not reinstalled it (OMNIGENT_UPGRADE_PENDING)."*) ok "a damaged copy of the pinned release: said as that, not as a release that differs from itself" ;; *) no "a damaged copy is named" "$out" ;; esac
case "$out" in *"The plugin said why it has not replaced it: The plugin's own copy of Omnigent 0.23.0 is damaged (its core metadata is missing)"*) ok "...with the plugin's own sentence about the damage" ;; *) no "the damage sentence is printed" "$out" ;; esac
canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING"}}'
out="$(run report_omnigent_upgrade)"
case "$out" in *"damaged"*) no "a status without from, to and damage is not a damaged copy" "$out" ;; *"Omnigent ? is still installed here, and this release expects ?"*) ok "a status that names no release and no damage is not called a damaged copy" ;; *) no "no release named" "$out" ;; esac

# what comes from the plugin is printed, so it is cleaned of anything that a terminal acts on, and cut
"$NODE" -e '
  const long = "x".repeat(900);
  process.stdout.write(JSON.stringify({ upgrade: { code: "OMNIGENT_UPGRADE_PENDING", from: "0.16.0\u001b[2J", to: "0.23.0" },
    issue: { code: "OMNIGENT_UPGRADE_PENDING", message: "bad \u001b]0;title\u0007 text\nnext " + long } }));' > "$W/hostile.json"
canned "$(cat "$W/hostile.json")"
out="$(run report_omnigent_upgrade)"
if printf '%s' "$out" | LC_ALL=C grep -q "$(printf '\033\|\007')"; then no "no escape or bell character reaches the terminal" "$(printf '%s' "$out" | od -c | head -3)"; else ok "an escape sequence or bell in the plugin's text is not passed on"; fi
case "$out" in *"Omnigent ? is still installed"*) ok "...and a release that is not a release name is a question mark" ;; *) no "a hostile release name" "$out" ;; esac
longest="$(printf '%s\n' "$out" | awk '{ if (length($0) > m) m = length($0) } END { print m }')"
[ "$longest" -le 520 ] && ok "...and a long reason is cut ($longest characters in the longest line)" || no "a long reason is cut" "$longest"

for json in '{"phase":"ready","omnigentVersion":"0.23.0"}' '{"upgrade":{"code":"SOMETHING_ELSE","from":"1","to":"2"}}' 'not json' '' '[]' 'null'; do
  canned "$json"; out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
  [ "$out" = "rc=0" ] || { no "says nothing for: $json" "$out"; continue; }
done
[ "${out:-rc=0}" = "rc=0" ] && ok "nothing to say (up to date, another code, not JSON, empty, an array, null): nothing is said, and the exit status is 0"
printf '#!/bin/sh\nsleep 1\nexit 9\n' > "$BIN"; chmod 755 "$BIN"
out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
[ "$out" = "rc=0" ] && ok "a pi-omnigent that fails: nothing is said, exit 0 (the report never fails an install)" || no "a failing pi-omnigent" "$out"
mv "$BIN" "$W/pi-omnigent.away"
out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
[ "$out" = "rc=0" ] && ok "no pi-omnigent in this install: nothing is said, exit 0" || no "no pi-omnigent" "$out"
mv "$W/pi-omnigent.away" "$BIN"
mv "$PA/node/bin/node" "$W/node.away"; canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","from":"0.16.0","to":"0.23.0"}}'
out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
[ "$out" = "rc=0" ] && ok "no scoped node in this install: nothing is said, exit 0" || no "no node" "$out"
mv "$W/node.away" "$PA/node/bin/node"

echo "== B. main(): last, and only after steps that can have changed the plugin"
canned '{"upgrade":{"code":"OMNIGENT_UPGRADE_PENDING","from":"0.16.0","to":"0.23.0"}}'
for stage in wire service fetch; do
  out="$(run "stage_$stage() { :; }; main $stage; echo END")"
  last2="$(printf '%s\n' "$out" | tail -5)"
  case "$last2" in *"done: $stage"*"OMNIGENT_UPGRADE_PENDING"*"repair --update"*END*) ok "./install.sh $stage: the report comes after 'done:' and is the last of what the install says" ;; *) no "./install.sh $stage ends with the report" "$last2" ;; esac
done
for stage in omnigent node clis shared paseo piweb; do
  out="$(run "stage_$stage() { :; }; main $stage; echo END")"
  case "$out" in *"OMNIGENT_UPGRADE_PENDING"*) no "./install.sh $stage says nothing about the plugin's Omnigent" "$out" ;; *"done: $stage"*) : ;; *) no "./install.sh $stage runs" "$out" ;; esac
done
ok "./install.sh omnigent, node, clis, shared, paseo and piweb: they cannot have changed the plugin, so they say nothing of it"
out="$(run "stage_wire() { return 1; }; main wire; echo END")"
case "$out" in *OMNIGENT_UPGRADE_PENDING*) no "a failed install does not add the report" "$out" ;; *) ok "an install that fails does not add the report to its error" ;; esac
grep -q 'report_omnigent_upgrade || true' "$HERE/install.sh" && ok "main() calls it as 'report_omnigent_upgrade || true': it cannot make a good install fail" || no "main() cannot fail on it" ""

echo "== C. the REAL plugin, over an Omnigent 0.16.0 that it manages"
unpack() {   # unpack URL SHA256 DIRECTORY
  curl -fsSL --retry 3 -o "$W/package.tgz" "$1" || die "cannot read $1"
  [ "$(sha256_file "$W/package.tgz")" = "$2" ] || die "$1 does not have the sha256 of lib/pins.sh"
  mkdir -p "$3"; tar xzf "$W/package.tgz" --strip-components=1 -C "$3" || die "cannot unpack $1"
}
unpack "$PIN_OMNIGENT_PLUGIN_TGZ" "$PIN_OMNIGENT_PLUGIN_SHA256" "$PA/plugins/pi-omnigent-plugin"
PLUGIN_PIN="$(sed -n "s/^  omnigent: '\([^']*\)',\$/\1/p" "$PA/plugins/pi-omnigent-plugin/src/installer.mjs" | head -1)"
[ -n "$PLUGIN_PIN" ] || die "cannot read the Omnigent pin from the plugin's src/installer.mjs"
cp "$HERE/rootfs/bin/pi-omnigent" "$HERE/rootfs/bin/pi-agent-env.sh" "$PA/bin/"; chmod 755 "$PA/bin/pi-omnigent"
STATE="$PA/data/omnigent-plugin"
mkdir -p "$STATE/bin" "$STATE/uv/tools/omnigent/bin"
for d in "$STATE/bin" "$STATE/uv/tools/omnigent/bin"; do
  printf '#!/bin/sh\n[ "$1" = --version ] && { echo "omnigent, version 0.16.0"; exit 0; }\nexit 1\n' > "$d/omnigent"; chmod 755 "$d/omnigent"
done
PA_ENVX=(PI_OMNIGENT_BIN="$STATE/bin/omnigent")      # as in tests/omnigent-fresh-install.sh: a copy of this computer must not decide
out="$(run report_omnigent_upgrade)"
case "$out" in *"Omnigent 0.16.0 is still installed here, and this release expects $PLUGIN_PIN (OMNIGENT_UPGRADE_PENDING)."*) ok "the plugin's own status names what it manages (0.16.0) and what it pins ($PLUGIN_PIN): the report reads it" ;; *) no "the report understands the plugin's status" "$out" ;; esac
case "$out" in *"has not tried yet"*) ok "...before the plugin has recorded a reason: that it has not tried yet" ;; *) no "no reason recorded yet" "$out" ;; esac
case "$out" in *"$PA/bin/pi-omnigent repair --update"*) ok "...and the command, through the wrapper that this install keeps" ;; *) no "the command" "$out" ;; esac
# The plugin remembers why its last attempt did not replace Omnigent in replace/attempt.json (and says it in status, in its own
# three languages): a refusal for the disk, written the way the plugin writes it.
mkdir -p "$STATE/replace"
"$NODE" -e '
  const fs = require("node:fs"); const [file, from, to] = process.argv.slice(1);
  fs.writeFileSync(file, JSON.stringify({ schema: 1, at: new Date().toISOString(), upgrade: { state: "pending", from, to, reason: "low-disk", free: 1500000000, needed: 2300000000 } }), { mode: 0o600 });' "$STATE/replace/attempt.json" 0.16.0 "$PLUGIN_PIN"
out="$(run report_omnigent_upgrade)"
case "$out" in *"The plugin said why it has not replaced it: Omnigent 0.16.0 is still installed and working. $PLUGIN_PIN was not installed: 1.4 GiB free where the plugin keeps it, about 2.1 GiB needed"*) ok "with the plugin's own record of a refusal for the disk (replace/attempt.json): its English sentence, with the free and needed sizes" ;; *) no "the plugin's own reason is printed in English" "$out" ;; esac
case "$out" in *"has not tried yet"*) no "...and not that it has not tried" "$out" ;; *) ok "...and not that it has not tried" ;; esac
rm -rf "$STATE/replace"
"$NODE" -e '
  const fs = require("node:fs"); const file = process.argv[1];
  fs.writeFileSync(file, JSON.stringify({ enabled: true, phase: "needs-login", issue: { code: "OMNIGENT_UPGRADE_PENDING",
    message: "Omnigent 0.16.0 was not replaced because the disk has less than 1 GiB free (OMNIGENT_UPGRADE_PENDING). Free some space, then retry." } }), { mode: 0o600 });' "$STATE/state.json"
out="$(run report_omnigent_upgrade)"
case "$out" in *"The plugin said why it has not replaced it: Omnigent 0.16.0 was not replaced because the disk has less than 1 GiB free"*) ok "with the reason in the plugin's state (as its installer writes it for low-disk): the plugin's own sentence is printed" ;; *) no "the recorded reason is printed" "$out" ;; esac
# `pi-omnigent repair --update` that was refused stores the issue with the Chinese sentence as its message and the English one
# as its details (src/runtime.mjs, prepareReplacement): the English one is what an install log should say.
"$NODE" -e '
  const fs = require("node:fs"); const file = process.argv[1];
  fs.writeFileSync(file, JSON.stringify({ enabled: true, phase: "error", issue: { code: "OMNIGENT_UPGRADE_PENDING",
    message: "Omnigent 0.16.0 仍在運作中。請先釋出空間。", details: ["Omnigent 0.16.0 is still installed and working. Free some space, then run pi-omnigent repair --update."] } }), { mode: 0o600 });' "$STATE/state.json"
out="$(run report_omnigent_upgrade)"
case "$out" in *"The plugin said why it has not replaced it: Omnigent 0.16.0 is still installed and working. Free some space, then run pi-omnigent repair --update."*) ok "a refusal that the plugin stored (Chinese message, English details): the English details are printed" ;; *) no "the stored English details are printed" "$out" ;; esac
case "$out" in *"請先釋出空間"*) no "...and not the Chinese message" "$out" ;; *) ok "...and not the Chinese message" ;; esac
printf '#!/bin/sh\n[ "$1" = --version ] && { echo "omnigent, version %s"; exit 0; }\nexit 1\n' "$PLUGIN_PIN" > "$STATE/bin/omnigent"
printf '#!/bin/sh\n[ "$1" = --version ] && { echo "omnigent, version %s"; exit 0; }\nexit 1\n' "$PLUGIN_PIN" > "$STATE/uv/tools/omnigent/bin/omnigent"
out="$(run 'report_omnigent_upgrade; echo "rc=$?"')"
[ "$out" = "rc=0" ] && ok "once the plugin manages the pinned release, nothing is said" || no "up to date says nothing" "$out"

echo
printf 'omnigent upgrade report: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
