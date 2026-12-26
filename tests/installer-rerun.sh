#!/bin/bash
# Re-running the installer over an existing install must converge, not fail.
#
# Why this exists. docs say "to update, install the pkg again" (or run ./install.sh again). On a Mac that was
# already installed -- found on the second Mac, a cut-over one -- the omnigent stage stopped with
#
#   error: A virtual environment already exists at `.../omnigent/venv`. Use the `--clear` flag or set
#   UV_VENV_CLEAR=1 to replace the existing virtual environment      (install.sh exit=2)
#
# because uv (0.12.x, the pinned one) refuses to create a venv over a non-empty directory unless told to. By then
# the earlier stages had already replaced the plugin tree and the pi-web tree, so the machine was left half
# updated: the wire and service stages, which put the scripts and the patches back, never ran.
#
#   tests/installer-rerun.sh
#
# Hermetic: a temp install root and a stand-in `uv` that behaves like the pinned one where it matters (it refuses
# to create a venv over a non-empty directory without --clear / --allow-existing, and says so the way uv does).
# Nothing is downloaded and nothing outside the temp directory is touched. A final check runs the REAL pinned uv
# on a scratch directory when one is at hand, so the stand-in cannot drift from the real thing unnoticed.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n        %s\n' "$1" "${2:-}"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; }
# The check against the REAL pinned uv is a layer that needs a real program: a SKIP on a machine without it, a FAIL where it
# must run (PA_TEST_REQUIRE_REAL=1, or empty and CI is true; PA_TEST_REQUIRE_REAL=0 skips on purpose). PI_TEST_UV names the
# uv; tests/ci-real-environment.sh installs the pinned one and exports it.
skip_real() {
  case "${PA_TEST_REQUIRE_REAL:-${CI:-}}" in
    1|true) no "$1" "required here (PA_TEST_REQUIRE_REAL=1 or CI=true), so it is not skipped: build the environment with tests/ci-real-environment.sh, or set PA_TEST_REQUIRE_REAL=0 to skip these layers on purpose" ;;
    *) skip "$1" ;;
  esac
}
# shellcheck source=../lib/pins.sh
. "$HERE/lib/pins.sh"

W="$(mktemp -d "${TMPDIR:-/tmp}/pa-rerun.XXXXXX")" || exit 2
trap 'rm -rf "$W"' EXIT
PA="$W/pa"; mkdir -p "$PA/bin" "$W/home"

cat > "$PA/bin/uv" <<EOF
#!/bin/bash
# stand-in for the pinned uv ($PIN_UV_VERSION): only what the omnigent stage calls
# every call is noted: the command word, and the cache and link mode it was given
printf '%s|%s|%s\\n' "\${1:-}" "\${UV_CACHE_DIR-}" "\${UV_LINK_MODE-}" >> "$W/uv.calls"
case "\${1:-}" in
  --version) echo "uv $PIN_UV_VERSION (stand-in)"; exit 0 ;;
  python)                                                 # uv python install --no-bin <ver>
    # the real one renames libpython next, finding the tool through PATH, and carries on if that fails
    [ -z "\${PA_TEST_UV_RENAMES:-}" ] || install_name_tool -id /x/libpython3.12.dylib /x/libpython3.12.dylib || true
    exit 0 ;;
  venv)
    shift; clear=0; allow=0; target=""
    while [ \$# -gt 0 ]; do
      case "\$1" in
        --clear|-c) clear=1 ;;
        --allow-existing) allow=1 ;;
        --python) shift ;;
        -*) ;;
        *) target="\$1" ;;
      esac; shift
    done
    if [ -e "\$target" ] && [ -n "\$(ls -A "\$target" 2>/dev/null)" ] && [ "\$clear" = 0 ] && [ "\$allow" = 0 ]; then
      echo "error: A virtual environment already exists at \\\`\$target\\\`. Use the \\\`--clear\\\` flag or set UV_VENV_CLEAR=1 to replace the existing virtual environment" >&2
      exit 2
    fi
    [ "\$clear" = 1 ] && rm -rf "\$target"
    mkdir -p "\$target/bin"
    printf '#!/bin/bash\\nexit 0\\n' > "\$target/bin/python"; chmod 755 "\$target/bin/python"
    echo made > "\$target/pyvenv.cfg"
    exit 0 ;;
  pip)       # uv pip sync --python <venv python> --require-hashes <lock>
    [ -z "\${PA_TEST_UV_FAIL_SYNC:-}" ] || { echo "stand-in uv: the sync was made to fail" >&2; exit 5; }
    [ -x "\$(echo "\$*" | sed -n 's/.*--python \\([^ ]*\\).*/\\1/p')" ] || { echo "stand-in uv: the venv python is missing" >&2; exit 3; }
    exit 0 ;;
esac
echo "stand-in uv: unexpected call: \$*" >&2; exit 4
EOF
chmod 755 "$PA/bin/uv"

run_stage() {   # run_stage LABEL  -> exit status of `install.sh omnigent` over $PA
  env -i HOME="$W/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin PI_AGENT_HOME="$PA" PA_TEST_UV_FAIL_SYNC="${PA_TEST_UV_FAIL_SYNC:-}" /bin/bash "$HERE/install.sh" omnigent > "$W/$1.log" 2>&1
}

echo "== the omnigent stage, over a fresh install root, then over the install it just made"
if run_stage first; then ok "first run (nothing installed yet): exit 0"; else no "first run (nothing installed yet): exit 0" "$(tail -3 "$W/first.log")"; fi
[ -x "$PA/omnigent/venv/bin/python" ] && ok "...and it left a working venv" || no "...and it left a working venv" "no $PA/omnigent/venv/bin/python"
cmp -s "$HERE/vendor/omnigent-requirements.lock" "$PA/omnigent/requirements.lock" \
  && ok "...and kept the requirements it installed from (an Intel Mac's plugin install resolves against them)" \
  || no "...and kept the requirements it installed from (an Intel Mac's plugin install resolves against them)" "no identical $PA/omnigent/requirements.lock"
if run_stage second; then ok "second run, over the existing install: exit 0 (it converges instead of stopping)"; else no "second run, over the existing install: exit 0 (it converges instead of stopping)" "$(grep -i -m1 'error' "$W/second.log" | cut -c1-200)"; fi
[ -x "$PA/omnigent/venv/bin/python" ] && ok "...and the venv is still there and working" || no "...and the venv is still there and working" "no $PA/omnigent/venv/bin/python"

echo "== the wheel cache: the plugin's own, shared, copied and not linked, and the one of earlier releases is gone"
# Until 0.2.19 the stage kept its wheels in tmp/uv-cache (about 450 MB, never emptied), and the plugin kept the same
# wheels again in data/omnigent-plugin/uv-cache. Now the stage fills the plugin's cache, so the wheels are fetched and
# kept once (docs/OPERATIONS-GOTCHAS.md section 28, "Disk"), and the venv is a copy of what is in it (hardlinks would
# give every cache file a second name, and the plugin's guard refuses files with two names).
CACHE="$PA/data/omnigent-plugin/uv-cache"
last_call() { grep "^$1|" "$W/uv.calls" | tail -1; }
: > "$W/uv.calls"
if run_stage cache; then ok "the stage runs"; else no "the stage runs" "$(tail -3 "$W/cache.log" | cut -c1-200)"; fi
[ "$(last_call pip | cut -d'|' -f2)" = "$CACHE" ] && ok "uv pip sync gets the plugin's cache: data/omnigent-plugin/uv-cache under PI_AGENT_HOME" || no "uv pip sync gets the plugin's cache" "$(last_call pip)"
bad=""; for c in python venv pip; do [ "$(last_call $c | cut -d'|' -f2)" = "$CACHE" ] || bad="$bad $c"; done
[ -z "$bad" ] && ok "...and so do uv python install and uv venv: no uv call of the stage uses another cache" || no "every uv call uses the one cache" "different for:$bad"
[ "$(last_call pip | cut -d'|' -f3)" = copy ] && ok "on Linux the venv is a copy of the cache (UV_LINK_MODE=copy), not hard links into it" || no "UV_LINK_MODE=copy on Linux" "$(last_call pip)"
case "$(uname -s)" in Linux) : ;; *) echo "  note  this machine is not Linux; the Linux answer above is what install.sh gives when uname says Linux" ;; esac
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
[ "$(mode "$PA/data/omnigent-plugin")" = 700 ] && ok "the plugin's folder is private (700), as the plugin makes it, when the stage makes it first" || no "the plugin's folder is created private" "$(mode "$PA/data/omnigent-plugin")"
[ -d "$PA/data" ] && [ "$(mode "$PA/data")" != 700 ] && ok "...and the folders above it are made as they always were (data is $(mode "$PA/data"))" || no "only the last folder is private" "data is $(mode "$PA/data")"
chmod 755 "$PA/data/omnigent-plugin"
run_stage cache2 && [ "$(mode "$PA/data/omnigent-plugin")" = 755 ] && ok "a folder that is there is left as it is (the stage does not change anybody's modes)" || no "an existing folder keeps its mode" "$(mode "$PA/data/omnigent-plugin")"
chmod 700 "$PA/data/omnigent-plugin"

# the cache of earlier releases
mkdir -p "$PA/tmp/uv-cache/archive-v0/x"; echo wheel > "$PA/tmp/uv-cache/archive-v0/x/file"
if run_stage legacy && [ ! -e "$PA/tmp/uv-cache" ]; then ok "the cache of earlier releases (tmp/uv-cache) is removed once the stage has worked"; else no "tmp/uv-cache is removed after a good run" "$(ls -A "$PA/tmp" 2>&1 | head -3 | tr '\n' ' ')"; fi
grep -q "removed .*tmp/uv-cache" "$W/legacy.log" && ok "...and the log says so" || no "the log names what was removed" "$(grep -c . "$W/legacy.log") lines"
mkdir -p "$PA/tmp/uv-cache/archive-v0/x"; echo wheel > "$PA/tmp/uv-cache/archive-v0/x/file"
if PA_TEST_UV_FAIL_SYNC=1 run_stage failed; then no "a failed sync fails the stage" "exit 0"; else ok "a sync that fails fails the stage"; fi
[ -e "$PA/tmp/uv-cache/archive-v0/x/file" ] && ok "...and then the old cache stays: it is removed only after the stage has worked" || no "the old cache is kept when the stage fails" "gone"
mkdir -p "$W/someone-elses-cache"; echo mine > "$W/someone-elses-cache/file"; rm -rf "$PA/tmp/uv-cache"; ln -s "$W/someone-elses-cache" "$PA/tmp/uv-cache"
run_stage link && [ -f "$W/someone-elses-cache/file" ] && [ -L "$PA/tmp/uv-cache" ] && ok "a tmp/uv-cache that is a link is left alone (nothing behind it is removed)" || no "a linked tmp/uv-cache is not followed" "$(ls -la "$PA/tmp" 2>&1 | head -4 | tr '\n' ' ')"
rm -f "$PA/tmp/uv-cache"

# nothing is written under PI_AGENT_DATA_DIR: the installer writes under PI_AGENT_HOME, as every stage does
mkdir -p "$W/elsewhere"
env -i HOME="$W/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin PI_AGENT_HOME="$PA" PI_AGENT_DATA_DIR="$W/elsewhere" /bin/bash "$HERE/install.sh" omnigent > "$W/datadir.log" 2>&1; rc=$?
[ "$rc" = 0 ] && [ -z "$(ls -A "$W/elsewhere")" ] && ok "with PI_AGENT_DATA_DIR set to another folder, nothing is written there (the cache is where PI_AGENT_HOME says: the plugin then downloads for itself, as before)" \
  || no "PI_AGENT_DATA_DIR is not written to" "rc=$rc $(ls -A "$W/elsewhere" | head -3 | tr '\n' ' ')"
[ "$(last_call pip | cut -d'|' -f2)" = "$CACHE" ] && ok "...and the cache stayed under PI_AGENT_HOME/data" || no "the cache is under PI_AGENT_HOME" "$(last_call pip)"

echo "== a half-made venv left by an interrupted earlier run"
rm -rf "$PA/omnigent/venv"; mkdir -p "$PA/omnigent/venv/lib"; echo junk > "$PA/omnigent/venv/lib/stale"
if run_stage third; then ok "a non-empty leftover directory is replaced, exit 0"; else no "a non-empty leftover directory is replaced, exit 0" "$(grep -i -m1 'error' "$W/third.log" | cut -c1-200)"; fi
[ ! -e "$PA/omnigent/venv/lib/stale" ] && ok "...the stale file is gone (the venv was recreated, not reused)" || no "...the stale file is gone (the venv was recreated, not reused)" "still there"

echo "== a Mac without the Command Line Tools: uv's install_name_tool must not reach the stub that opens the install dialog"
# Measured on an Intel Mac with the tools moved away: this one call is the only stub a whole install reaches, and
# it opens the dialog. A simulated Mac, so it runs anywhere: uname says Darwin, xcode-select knows no developer
# directory, and install_name_tool plays the one in /usr/bin and logs each call.
if [ ! -e /usr/bin/python3 ]; then
  echo "  SKIP  no /usr/bin/python3 here, which is what the check looks for"
else
  REALUNAME="$(command -v uname)"
  SIM="$W/sim"; mkdir -p "$SIM" "$W/clt/usr/bin" "$W/no-clt"
  printf '#!/bin/bash\n[ "${1:-}" = -s ] && { echo Darwin; exit 0; }\nexec %s "$@"\n' "$REALUNAME" > "$SIM/uname"
  printf '#!/bin/bash\nexit 2\n' > "$SIM/xcode-select"
  printf '#!/bin/bash\necho "$*" >> %s/name-tool.calls\nexit 1\n' "$W" > "$SIM/install_name_tool"
  printf '#!/bin/bash\nexit 0\n' > "$W/clt/usr/bin/python3"
  chmod 755 "$SIM/uname" "$SIM/xcode-select" "$SIM/install_name_tool" "$W/clt/usr/bin/python3"
  run_on_mac() {   # run_on_mac LABEL CLT_DIR -> exit status of `install.sh omnigent` on the simulated Mac
    : > "$W/name-tool.calls"
    env -i HOME="$W/home" PATH="$SIM:/usr/bin:/bin:/usr/sbin:/sbin" PI_AGENT_HOME="$PA" PI_AGENT_CLT_DIR="$2" PA_TEST_UV_RENAMES=1 \
      /bin/bash "$HERE/install.sh" omnigent > "$W/$1.log" 2>&1
  }
  calls() { wc -l < "$W/name-tool.calls" | tr -d ' '; }
  if run_on_mac no-tools "$W/no-clt"; then ok "no tools: the stage exits 0"; else no "no tools: the stage exits 0" "$(tail -3 "$W/no-tools.log" | cut -c1-200)"; fi
  [ "$(calls)" = 0 ] && ok "no tools: uv's rename never reaches the stub, so no dialog" || no "no tools: uv's rename never reaches the stub, so no dialog" "the stub was called $(calls) time(s)"
  [ ! -e "$PA/tmp/no-dev-tools" ] && ok "no tools: the stand-in is gone afterwards" || no "no tools: the stand-in is gone afterwards" "$(ls "$PA/tmp/no-dev-tools" 2>/dev/null)"
  if run_on_mac with-tools "$W/clt"; then ok "with the tools: the stage exits 0"; else no "with the tools: the stage exits 0" "$(tail -3 "$W/with-tools.log" | cut -c1-200)"; fi
  [ "$(last_call pip | cut -d'|' -f3)" = clone ] && ok "on a Mac the venv is made as uv does there, a clone of the cache (UV_LINK_MODE=clone: copy on write, shares nothing writable)" || no "UV_LINK_MODE=clone on macOS" "$(last_call pip)"
  [ "$(calls)" = 1 ] && ok "with the tools: uv's rename reaches the real tool, as it always did" || no "with the tools: uv's rename reaches the real tool, as it always did" "it was called $(calls) time(s)"
fi

echo "== the service stage on Linux, over a pi-web that runs already: an upgrade takes effect at its next start, and says so"
# systemctl and loginctl are stand-ins that note what they are asked; the real ones are never called.
SVC="$W/svc"; mkdir -p "$SVC"
# A free port of this machine for the stage (PI_WEB_PORT), not 30141: a machine that runs its own Pi Agent or the Pi Web
# desktop app holds that one, and the stage then (rightly) warns that the port is taken.
free_port() {
  python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()' 2>/dev/null \
    || node -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})' 2>/dev/null
}
SVC_PORT="$(free_port)"
case "$SVC_PORT" in ''|*[!0-9]*) SVC_PORT=$(( 40000 + RANDOM % 20000 )) ;; esac
printf '#!/bin/bash\necho "$*" >> %s/systemctl.calls\ncase "$*" in *is-active*) [ -e %s/pi-web-runs ] ;; esac\n' "$W" "$W" > "$SVC/systemctl"
printf '#!/bin/bash\nexit 0\n' > "$SVC/loginctl"; chmod 755 "$SVC/systemctl" "$SVC/loginctl"
run_service() {   # run_service LABEL -> exit status of the service stage
  : > "$W/systemctl.calls"
  env -i HOME="$W/home" USER=nobody PATH="$SVC:/usr/bin:/bin" PI_AGENT_HOME="$PA" PI_WEB_PORT="$SVC_PORT" \
    /bin/bash -c 'source "$1/install.sh"; OS=linux; stage_service' _ "$HERE" > "$W/$1.log" 2>&1
}
restart='systemctl --user restart pi-web.service'
if run_service fresh && grep -q 'enabled + started' "$W/fresh.log" && ! grep -q WARN "$W/fresh.log"; then ok "not running: started, and nothing to add (on a free port, $SVC_PORT)"; else no "not running: started, and nothing to add (on a free port, $SVC_PORT)" "$(tail -3 "$W/fresh.log" | cut -c1-200)"; fi
touch "$W/pi-web-runs"
if run_service running && grep -q "WARN.*still runs the version from before.*$restart" "$W/running.log" && ! grep -q 'enabled + started' "$W/running.log"; then ok "running: the log names the restart that is still to be done"; else no "running: the log names the restart that is still to be done" "$(tail -3 "$W/running.log" | cut -c1-200)"; fi
if grep -q 'enable --now pi-web.service' "$W/systemctl.calls" && ! grep -q restart "$W/systemctl.calls"; then ok "...and the installer does not restart it: it may run inside that service"; else no "...and the installer does not restart it: it may run inside that service" "$(tr '\n' '|' < "$W/systemctl.calls" | cut -c1-200)"; fi

echo "== the stand-in matches the real pinned uv (only when one is at hand)"
REALUV=""
for c in "${PI_TEST_UV:-}" "${PI_AGENT_HOME:-$HOME/.local/share/pi-agent}/bin/uv"; do
  [ -n "$c" ] && [ -x "$c" ] && [ "$("$c" --version 2>/dev/null | awk '{print $2}')" = "$PIN_UV_VERSION" ] && { REALUV="$c"; break; }
done
RPY="$(command -v python3 || true)"
if [ -z "$REALUV" ] || [ -z "$RPY" ] || ! "$RPY" -c 'import sys' 2>/dev/null; then
  skip_real "no uv $PIN_UV_VERSION (set PI_TEST_UV) or no python3 here"
else
  export UV_CACHE_DIR="$W/uvcache" UV_PYTHON_PREFERENCE=only-system
  "$REALUV" venv --python "$RPY" "$W/real" >/dev/null 2>&1
  "$REALUV" venv --python "$RPY" "$W/real" >/dev/null 2>&1; r1=$?
  "$REALUV" venv --clear --python "$RPY" "$W/real" >/dev/null 2>&1; r2=$?
  if [ "$r1" != 0 ] && [ "$r2" = 0 ]; then ok "real uv $PIN_UV_VERSION: a second venv without a flag fails (exit $r1), with --clear it succeeds"; else no "real uv $PIN_UV_VERSION: a second venv without a flag fails, with --clear it succeeds" "without flag exit $r1, with --clear exit $r2"; fi
fi

echo
printf 'installer re-run: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
