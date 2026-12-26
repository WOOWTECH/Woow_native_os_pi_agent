#!/usr/bin/env bash
# Shared helpers + canonical paths for the native Pi Agent installer.

: "${PI_AGENT_HOME:=${XDG_DATA_HOME:-$HOME/.local/share}/pi-agent}"
export PI_AGENT_HOME

PA_NODE_DIR="$PI_AGENT_HOME/node"
PA_PIWEB_DIR="$PI_AGENT_HOME/piweb"
PA_PLUGINS_DIR="$PI_AGENT_HOME/plugins"
PA_PASEO_RUNTIME_DIR="$PI_AGENT_HOME/paseo-runtime"
PA_OMNIGENT_DIR="$PI_AGENT_HOME/omnigent"
PA_CLIS_DIR="$PI_AGENT_HOME/clis"
PA_SHARED_RUNTIME_DIR="$PI_AGENT_HOME/shared-runtime"
PA_BIN_DIR="$PI_AGENT_HOME/bin"
PA_DATA_DIR="$PI_AGENT_HOME/data"
PA_HOME_DIR="$PI_AGENT_HOME/home"
PA_LOG_DIR="$PI_AGENT_HOME/logs"
PA_TMP_DIR="$PI_AGENT_HOME/tmp"

log()  { printf '\033[1;36m[pi-agent]\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m[pi-agent] WARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[pi-agent] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# The scoped Node has to be on PATH for anything npm spawns, not just for the
# npm process itself: a package's lifecycle script runs through `sh -c` and calls
# a bare `node` (claude-code's install.cjs does). On a host that happens to have
# a system Node this works by accident; on a clean macOS there is none, and the
# install fails with `sh: node: command not found`.
PA_NODE() { PATH="$PA_NODE_DIR/bin:$PATH" "$PA_NODE_DIR/bin/node" "$@"; }
PA_NPM()  { PATH="$PA_NODE_DIR/bin:$PATH" "$PA_NODE_DIR/bin/node" "$PA_NODE_DIR/bin/npm" "$@"; }

# Total RAM in MiB (Linux /proc/meminfo, macOS sysctl).
pa_ram_mib() {
  if [ -r /proc/meminfo ]; then awk '/^MemTotal:/{print int($2/1024)}' /proc/meminfo
  else s="$(sysctl -n hw.memsize 2>/dev/null)"; [ -n "$s" ] && echo $((s / 1048576)) || echo 4096
  fi
}

# How many parallel workers the Next.js build may use, and how big the V8 heap
# may get. The build is the one memory-hungry step in the whole install, and the
# machines this runs on are not CI boxes -- an 8 GB laptop with the user's own
# work open is a normal target, and the default (one worker per core, heap sized
# from total RAM) is what makes a build swap the machine to a standstill.
pa_build_workers() {
  local mib; mib="$(pa_ram_mib)"
  if   [ "$mib" -lt 6000 ];  then echo 1
  elif [ "$mib" -lt 12000 ]; then echo 2
  else echo 3; fi
}
pa_build_heap_mib() {
  local mib; mib="$(pa_ram_mib)"
  if   [ "$mib" -lt 6000 ];  then echo 1536
  elif [ "$mib" -lt 12000 ]; then echo 2560
  else echo 4096; fi
}

sha256_of() {
  if have sha256sum; then sha256sum "$1" | awk '{print $1}'
  elif have shasum; then shasum -a 256 "$1" | awk '{print $1}'
  else die "no sha256 tool found"; fi
}

# fetch_verify URL SHA256 DEST
#
# PI_AGENT_ASSET_CACHE (optional) names a directory of assets fetched beforehand,
# for a machine whose download of one keeps failing: on 2026-11-09 GitHub
# answered HTTP 504 to all five tries for the Omnigent plugin's release asset,
# and the install stopped. A file there named like the URL's last part (the
# asset's own name, e.g. woowtech-pi-omnigent-plugin-0.3.31.tgz) or like DEST is
# copied instead of downloading. The sha256 check runs either way, so a stale or
# wrong copy stops the install just as a bad download would.
#
# Retries: 10 s apart, up to 10 tries within 300 s. curl's own backoff (1, 2, 4,
# 8, 16 s) gave a 5xx about 30 s in all to clear.
fetch_verify() {
  local url="$1" sha="$2" dest="$3" got name cached=""
  if [ -n "${PI_AGENT_ASSET_CACHE:-}" ]; then
    for name in "${url##*/}" "$(basename "$dest")"; do
      if [ -n "$name" ] && [ -f "$PI_AGENT_ASSET_CACHE/$name" ]; then cached="$PI_AGENT_ASSET_CACHE/$name"; break; fi
    done
  fi
  # Vendored candidate file URLs are local paths, possibly with spaces/CJK.
  # Copy directly instead of asking curl to URL-decode an unescaped path.
  if [ -z "$cached" ]; then
    case "$url" in file://*) cached="${url#file://}" ;; esac
  fi
  if [ -n "$cached" ]; then
    log "use $(basename "$dest") from $cached"
    cp "$cached" "$dest" || die "cannot copy $cached"
  else
    log "download $(basename "$dest")"
    curl -fSL --retry 10 --retry-all-errors --retry-delay 10 --retry-max-time 300 "$url" -o "$dest" \
      || die "download failed: $url (to install from a copy: put ${url##*/} in a directory and set PI_AGENT_ASSET_CACHE to it)"
  fi
  got="$(sha256_of "$dest")"
  [ "$got" = "$sha" ] || die "sha256 mismatch for $(basename "$dest")${cached:+ (copied from $cached)}: expected $sha got $got"
}

# Portable shims for the places GNU and BSD userland differ. macOS ships bash
# 3.2 (no mapfile), BSD stat/sed, and no GNU coreutils, so anything below is
# what the installer uses instead of the Linux-only spelling.

# File mode in octal, e.g. 600.
pa_stat_mode() {
  stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1" 2>/dev/null
}

# Homebrew is optional, and a non-login shell (ssh, launchd) does not have it on
# PATH even when it is installed, so look where it actually lives.
pa_brew() {
  if command -v brew >/dev/null 2>&1; then command -v brew; return 0; fi
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$b" ] && { echo "$b"; return 0; }
  done
  return 1
}

# True when this Mac's /usr/bin/python3 is only the Command Line Tools stub: no
# python3 in the Command Line Tools, and none in the developer directory
# xcode-select points at (CLT or Xcode.app). Running the stub opens the
# "install the command line developer tools?" dialog, and so do xcrun and git
# on such a Mac -- so none of them is run to find out; this only looks at files
# and asks xcode-select, which reports and never prompts.
# PI_AGENT_CLT_DIR exists for tests, to stand in for a Mac without the tools.
pa_macos_python3_is_stub() {
  [ "$(uname -s)" = Darwin ] || return 1
  [ -e /usr/bin/python3 ] || return 1
  local clt="${PI_AGENT_CLT_DIR:-/Library/Developer/CommandLineTools}" dev
  [ -x "$clt/usr/bin/python3" ] && return 1
  if dev="$(xcode-select -p 2>/dev/null)" && [ -n "$dev" ] && [ -x "$dev/usr/bin/python3" ]; then
    return 1
  fi
  return 0
}

pa_os() {
  case "$(uname -s)" in
    Linux)  if grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; then echo wsl; else echo linux; fi ;;
    Darwin) echo macos ;;
    *)      echo unknown ;;
  esac
}
pa_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  echo x64 ;;
    aarch64|arm64) echo arm64 ;;
    *)             echo unknown ;;
  esac
}

# pa_check_install_root OPTIONAL STAGE... -- what a blank in the install location means for the stages of this run, said before
# anything is changed. A blank is a space or a tab in PI_AGENT_HOME, or in the PI_AGENT_DATA_DIR that the caller set. OPTIONAL is
# the stage that the run added by itself and goes on without when it fails (the automatic Antigravity of a new installation; empty
# when there is none): it is left out of the list that a refusal suggests, because named on a command line a stage is not optional.
#
# Only the Omnigent that the plugin installs for itself cannot run in such a folder, whatever the installer does, so only the
# stage `omnigent` is refused for it; a run without that stage goes on, with a warning (an earlier candidate of 0.2.19 refused
# every run, and a person who never uses Omnigent could not update at all). Why Omnigent cannot, measured with the pinned uv 0.12.10 and the plugin
# of this release over a scratch root with a blank (docs/OPERATIONS-GOTCHAS.md section 27), two ways, each one enough:
#   * uv splits the value of --constraints (and of -c and UV_CONSTRAINT) at blanks, so the plugin's `uv tool install
#     --constraints <root>/omnigent/requirements.lock` ends with "File not found" (or "failed to read from file", when that part
#     is a folder) for the part before the first blank, and the plugin says only "Omnigent dependency installation failed".
#     No stage of the installer passes that option to uv (the omnigent stage hands the lock over as a file name, which uv does
#     not split), so there is nothing here to hand over another way: the plugin runs that command by itself, when Pi Web starts;
#   * without the constraints, uv writes the Omnigent command as a shell script whose first line is /bin/sh, because a #! line
#     cannot hold a path with a blank, and the plugin's guard refuses it: MAINTENANCE_PRESERVATION_REQUIRED, reason
#     unsupported-python-console-script. That one is the plugin's, and it cannot be undone from here.
# A line break in a path is refused for every stage: no unit file holds one, and no stage is written for it. A path that is too
# long for the #! line is not checked here.
pa_check_install_root() {
  local optional="$1" where="" nl=$'\n' s rest="" has_omnigent="" msg
  shift
  case "$PI_AGENT_HOME" in *[[:space:]]*) where="PI_AGENT_HOME is '$PI_AGENT_HOME'" ;; esac
  case "${PI_AGENT_DATA_DIR-}" in *[[:space:]]*) where="${where:+$where, and }PI_AGENT_DATA_DIR is '$PI_AGENT_DATA_DIR'" ;; esac
  [ -n "$where" ] || return 0
  case "$PI_AGENT_HOME${PI_AGENT_DATA_DIR-}" in
    *"$nl"*) die "the install location has a line break in its path: $where. Nothing was changed.$nl  No stage of the installer is written for that: a path is one line in a unit file and in a log, and the programs that the stages start read it that way.$nl  Use a path without a blank: PI_AGENT_HOME=/a/folder/without/blanks ./install.sh (and PI_AGENT_DATA_DIR the same way, when you set it)." ;;
  esac
  for s in "$@"; do
    case "$s" in
      omnigent) has_omnigent=1 ;;
      *) if [ "$s" != "$optional" ]; then rest="$rest $s"; fi ;;
    esac
  done
  if [ -z "$has_omnigent" ]; then
    warn "the install location has a blank (a space or a tab) in its path: $where. Nothing in this run needs a path without one. Omnigent does: it cannot be set up or run from such a folder, and the stage omnigent is refused there (docs/OPERATIONS-GOTCHAS.md section 27)."
    return 0
  fi
  msg="stage omnigent cannot run in this install location: $where. Nothing was changed."
  msg="$msg$nl  Why: in a path with a blank uv splits the path of the constraints file and cannot read it, and the launcher that it writes is refused by the Omnigent plugin (MAINTENANCE_PRESERVATION_REQUIRED, unsupported-python-console-script); either one stops Omnigent. docs/OPERATIONS-GOTCHAS.md section 27."
  if [ -n "$rest" ]; then
    msg="$msg$nl  Every other stage works in such a folder. To install everything but Omnigent, run this again with the same environment and without that stage:$nl    ./install.sh$rest"
    if [ -n "$optional" ]; then msg="$msg$nl  ($optional, which this run would have added by itself, is not in that list: ./install.sh $optional installs it.)"; fi
  else
    msg="$msg$nl  This run has no other stage. Every other stage works in such a folder."
  fi
  die "$msg$nl  To have Omnigent as well, use a path without a blank: PI_AGENT_HOME=/a/folder/without/blanks ./install.sh (and PI_AGENT_DATA_DIR the same way, when you set it)."
}

# pa_unit_exec WORD and pa_unit_env NAME VALUE -- a path the way a systemd unit file needs it (the service stage). systemd splits
# ExecStart= and Environment= at blanks, so a root with a blank used to give a service that did not start (measured with
# systemd-analyze verify). A path without a blank is written as it always was; one with a blank in double quotes, with the
# characters that quotes do not protect written as systemd.syntax(7) reads them: a backslash and a double quote with a backslash,
# % (a specifier) doubled, and in ExecStart= $ (a variable) doubled.
pa_unit_exec() {
  case "$1" in
    *[[:space:]]*) printf '"%s"' "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/%/%%/g' -e 's/\$/$$/g')" ;;
    *) printf '%s' "$1" ;;
  esac
}
pa_unit_env() {
  case "$2" in
    *[[:space:]]*) printf '"%s=%s"' "$1" "$(printf '%s' "$2" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/%/%%/g')" ;;
    *) printf '%s=%s' "$1" "$2" ;;
  esac
}

# ----------------------------------------------------------------- disk space ---
# Whether the disk can hold an install, asked before anything is changed (docs/OPERATIONS-GOTCHAS.md section 28).
#
# Without it a full disk is found out in the middle: the stages replace the plugin and the Pi Web tree one after
# the other, so a run that stops there leaves the machine half updated, and the plugin's own Omnigent (a second
# 1.2 GB, installed by the plugin when Pi Web starts) fails with a uv error that never says "disk full".
#
# Sizes are MiB, what the stages wrote on a Linux x86-64 install on 2026-12-17/18 (macOS and arm64 differ by tens of
# MiB, not by an order). Each stage that is going to run has a line "stays extra label": what it leaves on disk
# ("stays") and what it needs beyond that while it runs ("extra"), for a first install (its own directory is not
# there yet) and for a run over an existing one, which builds the new tree next to the old and only then removes
# the old. The stages run one after the other, so what is needed is the highest total at any one moment, not the
# sum of everything.
#
# The last step is not one of the stages: it is what the Omnigent plugin does when Pi Web starts after the
# `service` stage (pa_disk_plugin_omnigent). It runs on what the stages left free, so it is counted last, and over
# an Omnigent that it has to replace it also wants room before it starts: the old copy, a new one and 1 GiB beside
# them, and the copy that an earlier replacement still keeps, if there is one (replacementDisk in the plugin's
# src/upgrade.mjs, from UPGRADE_MIN_FREE_BYTES, ENV_ESTIMATE_BYTES and keptBytes): without that row a disk could pass
# this check and still end with the replacement deferred (OMNIGENT_UPGRADE_PENDING, reason low-disk).

# MiB free on the file system that holds $1 (default $PI_AGENT_HOME) or, when that is not there yet, its nearest
# parent that is. `df -Pk` is POSIX -- one line per file system, 1024-byte blocks -- on Linux and on macOS alike.
# Prints nothing when df cannot say.
pa_free_mib() {
  local dir="${1:-$PI_AGENT_HOME}" kib
  while [ ! -d "$dir" ] && [ "$dir" != / ] && [ "$dir" != . ]; do dir="$(dirname "$dir")"; done
  kib="$(df -Pk "$dir" 2>/dev/null | awk 'NR == 2 { print $4 }')" || kib=""     # install.sh runs with -e and pipefail
  case "$kib" in ""|*[!0-9]*) return 0 ;; esac
  echo $((kib / 1024))
}

# MiB as GiB with one decimal.
pa_gib() { awk -v m="$1" 'BEGIN { printf "%.1f", m / 1024 }'; }

# What the plugin's Omnigent costs, measured on 2026-12-18 (du -sm, Linux x86-64, Python 3.12):
#   PA_PLUGIN_ENV_MIB      its tool environment of this release, uv tool install in copy mode: 579 (rounded up)
#   PA_PLUGIN_OLD_ENV_MIB  the one it replaces, the 0.16.0 that earlier releases installed: 565
#   PA_WHEELS_MIB          the wheels that the cache of such a host lacks for this release's lock, unpacked: 324, from the
#                          32 pins that the 0.16.0 environment does not have at the lock's version (about 132 MB on the
#                          wire; the pins that the lock itself changed since 0.2.18 are 4, 56 MiB)
#   PA_PLUGIN_FLOOR_MIB    the free space that must stay beside the old copy and the new one (1 GiB, UPGRADE_MIN_FREE_BYTES in
#                          the plugin's src/upgrade.mjs)
#   PA_PLUGIN_NEW_ENV_MIB  the least that the plugin takes a new copy to need (600, ENV_ESTIMATE_BYTES): it assumes the new copy
#                          is as large as the old one, and at least this
# The plugin replaces the environment by building the new one while the old is kept (until the new one is checked):
# the old environment is moved aside, which costs no space, so what the disk has to hold at the busiest moment is the
# new environment on top of the old. The old one is then not deleted: the plugin keeps it as the way back
# (pi-omnigent repair --rollback, the folder uv/tools/omnigent.previous of its state directory) until a host has
# connected from the new one, or for 7 days at the latest, so what is left afterwards is both environments: the whole
# new one on top of what was there. A copy that an earlier replacement still keeps when the next one is planned is on
# the disk as well, and is deleted when the new copy is accepted. The plugin's own rule is stricter than the busiest
# moment and is what decides whether it starts: it wants the old copy, a new one, the copy kept before (if any) and
# the floor free before it begins (its replacementDisk: 565 + 600 + 0 + 1024 = 2189 MiB for the 0.16.0 that earlier
# releases installed, of which no plugin has kept a copy).
PA_PLUGIN_ENV_MIB=580
PA_PLUGIN_OLD_ENV_MIB=565
PA_WHEELS_MIB=325
PA_PLUGIN_FLOOR_MIB=1024
PA_PLUGIN_NEW_ENV_MIB=600

# Is the venv of the omnigent stage the pinned release already? (its dist-info names it)
pa_omnigent_venv_is_pinned() {
  local d
  for d in "$PA_OMNIGENT_DIR"/venv/lib/python*/site-packages/omnigent-"${PIN_OMNIGENT_VERSION:-}".dist-info; do
    [ -d "$d" ] && return 0
  done
  return 1
}

# What one stage is going to write, as "stays extra label"; nothing for a stage that writes next to nothing.
# npm's download cache (~/.npm) is counted with the stage that fills it.
pa_disk_stage() {
  local state=again piweb_src=source
  [ -z "${PI_AGENT_PIWEB_ARTIFACT:-}" ] || piweb_src=artifact
  case "$1" in
    node)        [ -x "$PA_NODE_DIR/bin/node" ] || state=new ;;
    fetch)       [ -d "$PA_PLUGINS_DIR/pi-omnigent-plugin" ] || state=new ;;
    piweb)       [ -d "$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web" ] || state=new ;;
    clis)        [ -x "$PA_CLIS_DIR/claude/node_modules/.bin/claude" ] || state=new ;;
    shared)      [ -d "$PA_SHARED_RUNTIME_DIR" ] || state=new ;;
    paseo)       [ -d "$PA_PASEO_RUNTIME_DIR" ] || state=new ;;
    omnigent)    [ -x "$PA_OMNIGENT_DIR/venv/bin/python" ] || state=new ;;
    wire)        [ -x "$PA_BIN_DIR/pi-agent" ] || state=new ;;
    antigravity) [ -L "$PA_CLIS_DIR/antigravity/current" ] || state=new ;;
    *)           return 0 ;;     # preflight, service
  esac
  case "$1:$state:$piweb_src" in
    # A replaced Node keeps the old prefix at .node-previous (about 200 MB), so a run over an install counts the
    # same as a first one; 30 is the download.
    node:*)                  echo "203 30 Node.js" ;;
    fetch:new:*)             echo "7 15 the two plugins" ;;
    fetch:again:*)           echo "0 15 the two plugins" ;;
    # Source build: dependencies with the dev ones, then .next/cache, before they are dropped (about 1.6 GB at
    # most); the finished tree is 779 and npm keeps about 190 of what it downloaded. Prebuilt: the archive (200 for
    # linux-x64; 300 is kept for the Mac archives, which were not measured) next to the unpacked tree (779), over an
    # existing install the old tree stays until the new one is in.
    # Measured for Pi Web 0.25.0 with the combined adapter on linux-x64 (native 0.2.25): node_modules with the dev
    # dependencies 1055 MiB, .next/cache 472, the pruned tree 779 (node_modules 704, .next 46), the archive 200;
    # Pi Web 0.10.0 had 713 and an archive of about 300 (macOS sizes of 0.25.0 not measured).
    piweb:new:source)        echo "970 900 Pi Web (built from source)" ;;
    piweb:again:source)      echo "170 1600 Pi Web (built next to the old one)" ;;
    piweb:new:artifact)      echo "780 300 Pi Web (prebuilt)" ;;
    piweb:again:artifact)    echo "70 1080 Pi Web (prebuilt, next to the old one)" ;;
    # claude 292 + codex 401, and npm's cache (about 210). Over an install npm swaps one package tree at a time.
    clis:new:*)              echo "900 0 Claude Code and Codex" ;;
    clis:again:*)            echo "100 300 Claude Code and Codex" ;;
    shared:new:*)            echo "140 20 the shared runtime" ;;
    shared:again:*)          echo "20 130 the shared runtime" ;;
    # One release is a full install (720 now); an update that changes the lock adds one and keeps the one before.
    paseo:new:*)             echo "920 0 the Paseo runtime" ;;
    paseo:again:*)           echo "820 0 the Paseo runtime" ;;
    # Python 112 + the venv 472 + the wheels in uv's cache (446, and 20 of index pages). The cache is the plugin's own
    # ($PA_DATA_DIR/omnigent-plugin/uv-cache: install.sh stage_omnigent), the venv is a copy of it and not a link into
    # it, so the two add up. Over an install uv clears the old venv first; the same release adds next to nothing, a
    # release that changes the lock adds the wheels that the cache does not have yet (PA_WHEELS_MIB) and keeps the old.
    omnigent:new:*)          echo "1050 0 the Omnigent venv, Python and the wheel cache" ;;
    omnigent:again:*)        if pa_omnigent_venv_is_pinned; then echo "50 0 the Omnigent venv, Python and the wheel cache"
                             else echo "$((PA_WHEELS_MIB + 15)) 0 the Omnigent venv and the wheel cache (another release)"; fi ;;
    wire:new:*)              echo "60 0 scripts and links" ;;
    wire:again:*)            echo "5 10 scripts and links" ;;
    # One release is 633; the 110 MB download is next to it until it is unpacked. An Antigravity that is there is
    # taken to be the pinned one (the stage downloads again only when it is not, and it is the one optional stage).
    antigravity:new:*)       echo "633 110 Antigravity" ;;
    antigravity:again:*)     ;;
  esac
}

# MiB that the copy kept by an earlier replacement takes below the plugin's state directory $1 (the folder
# uv/tools/omnigent.previous, previousToolDir in the plugin's src/upgrade.mjs); 0 when there is none. Measured with du as
# the plugin measures it (du -sk, rounded up to whole MiB); a folder that cannot be measured counts as
# PA_PLUGIN_NEW_ENV_MIB, as the plugin takes ENV_ESTIMATE_BYTES then.
pa_plugin_kept_mib() {
  local dir="$1/omnigent-plugin/uv/tools/omnigent.previous" kib
  [ -d "$dir" ] || { echo 0; return 0; }
  kib="$(du -sk "$dir" 2>/dev/null | awk 'NR == 1 { print $1 }')" || kib=""     # install.sh runs with -e and pipefail
  case "$kib" in ""|*[!0-9]*) echo "$PA_PLUGIN_NEW_ENV_MIB"; return 0 ;; esac
  echo $(((kib + 1023) / 1024))
}

# The Omnigent that the plugin installs for itself ($PI_AGENT_DATA_DIR/omnigent-plugin) when Pi Web starts, which
# is what the service stage does. Called with the stages that are going to run, because the omnigent stage fills the
# plugin's wheel cache (it installs from the cache that the plugin installs from), and then the plugin finds the
# wheels there and downloads nothing. That holds only where both look at the same folder: the stage writes to
# $PA_DATA_DIR, the plugin reads PI_AGENT_DATA_DIR when that is set.
#   none there      the tool environment (580) and Python, and the wheels when no omnigent stage fills the cache:
#                   about 1200 with the cache (580 + 550 + slack), 700 without
#   the pinned one  nothing
#   another one     two rows, in this order. The room: the plugin does not start unless the old copy, a new one,
#                   the copy that an earlier replacement still keeps (none, as long as no plugin has kept one) and
#                   1 GiB are free (565 + 600 + 1024 MiB), which it asks for before it writes anything. The
#                   replacement: the new environment is built next to the old one, which is not deleted afterwards
#                   (it is kept for up to 7 days as the way back), so the whole new environment stays, and the
#                   wheels when the cache was not filled before; a copy kept by an earlier replacement is deleted
#                   when the new one is accepted, so its size comes off "stays" and counts as "extra" until then.
pa_disk_plugin_omnigent() {
  local data="${PI_AGENT_DATA_DIR:-$PA_DATA_DIR}" tool d warm=""
  tool="$data/omnigent-plugin/uv/tools/omnigent"
  case " $* " in *" omnigent "*) [ "$data" != "$PA_DATA_DIR" ] || warm=1 ;; esac
  if [ ! -d "$tool" ]; then
    if [ -n "$warm" ]; then echo "$((PA_PLUGIN_ENV_MIB + 120)) 0 Omnigent, installed by the plugin when Pi Web starts"
    else echo "1200 0 Omnigent, installed by the plugin when Pi Web starts"; fi
    return 0
  fi
  for d in "$tool"/lib/python*/site-packages/omnigent-"${PIN_OMNIGENT_VERSION:-}".dist-info; do
    [ -d "$d" ] && return 0
  done
  local new_env="$PA_PLUGIN_OLD_ENV_MIB" kept room_label="old copy, new copy, 1 GiB free" stays extra
  [ "$new_env" -ge "$PA_PLUGIN_NEW_ENV_MIB" ] || new_env="$PA_PLUGIN_NEW_ENV_MIB"
  kept="$(pa_plugin_kept_mib "$data")"
  [ "$kept" -eq 0 ] || room_label="old copy, new copy, the copy kept before, 1 GiB free"
  echo "0 $((PA_PLUGIN_OLD_ENV_MIB + new_env + kept + PA_PLUGIN_FLOOR_MIB)) the room the plugin wants: $room_label"
  # The old copy is kept, so the whole new environment stays; the copy kept before it is deleted once the new one is
  # accepted (it is on the disk until then, and comes off what stays).
  stays=$((PA_PLUGIN_ENV_MIB - kept)); [ "$stays" -ge 0 ] || stays=0
  extra=$((PA_PLUGIN_ENV_MIB - stays))
  if [ -n "$warm" ]; then echo "$stays $extra Omnigent, replaced by the plugin when Pi Web starts (the old copy is kept)"
  else echo "$((stays + PA_WHEELS_MIB)) $extra Omnigent, replaced by the plugin (the old copy is kept; and its wheels)"; fi
}

# "stays extra label" lines for these stages, in the order they run.
pa_disk_plan() {
  local s
  for s in "$@"; do pa_disk_stage "$s"; done
  case " $* " in *" service "*) pa_disk_plugin_omnigent "$@" ;; esac
}

PA_DISK_MARGIN_MIB=256

# pa_check_disk STAGE... -- stop, before anything is changed, when the disk cannot hold what these stages write.
# PI_AGENT_MIN_FREE_MB=<MiB> asks for that much free instead of the estimate; 0 turns the check off. When df gives
# no answer the check is skipped: a check that cannot measure must not stop an install that would have worked.
pa_check_disk() {
  local override="${PI_AGENT_MIN_FREE_MB-}" nl=$'\n' free plan stays extra label running=0 peak=0 here at="" rows="" need msg
  case "$override" in
    "") ;;
    0) log "disk space is not checked (PI_AGENT_MIN_FREE_MB=0)"; return 0 ;;
    *[!0-9]*) die "PI_AGENT_MIN_FREE_MB must be a whole number of MiB (0 turns the disk space check off), not '$override'" ;;
  esac
  plan="$(pa_disk_plan "$@")"
  if [ -z "$plan" ] && [ -z "$override" ]; then return 0; fi
  free="$(pa_free_mib "$PI_AGENT_HOME")"
  if [ -z "$free" ]; then warn "cannot read the free disk space of $PI_AGENT_HOME; installing without the disk space check"; return 0; fi
  while read -r stays extra label; do
    [ -n "$stays" ] || continue
    here=$((running + stays + extra))
    if [ "$here" -gt "$peak" ]; then peak="$here"; at="$label"; fi
    running=$((running + stays))
    rows="$rows    $(printf '%-58s %6s %6s' "$label" "$stays" "$extra")$nl"
  done <<< "$plan"
  need=$((peak + PA_DISK_MARGIN_MIB))
  [ -z "$override" ] || need="$override"
  if [ "$free" -ge "$need" ]; then
    log "disk space: $free MiB free where $PI_AGENT_HOME goes, about $need MiB needed${override:+ (PI_AGENT_MIN_FREE_MB)}"
    return 0
  fi
  msg="not enough free disk space where $PI_AGENT_HOME goes. Nothing was changed.$nl  free:   $free MiB ($(pa_gib "$free") GiB)"
  if [ -n "$override" ]; then
    msg="$msg$nl  needed: $need MiB ($(pa_gib "$need") GiB), as PI_AGENT_MIN_FREE_MB says"
  else
    msg="$msg$nl  needed: $need MiB ($(pa_gib "$need") GiB): the most these steps need at one time (${at:-none}), and $PA_DISK_MARGIN_MIB MiB to spare"
    msg="$msg$nl  The steps, in MiB ('stays' is what is still there afterwards, 'extra' what a step needs only while it runs):"
    msg="$msg$nl    $(printf '%-58s %6s %6s' step stays extra)$nl${rows%"$nl"}"
  fi
  die "$msg$nl  Free up space and run the installer again. The sizes are an estimate: PI_AGENT_MIN_FREE_MB=<MiB> asks for another amount, 0 skips the check."
}
