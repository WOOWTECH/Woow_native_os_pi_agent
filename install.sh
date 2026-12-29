#!/usr/bin/env bash
# Woow Native Pi Agent — installer (engineer bootstrap track).
#
# Assembles pinned upstream pieces into a native, non-container Pi Agent under
# $PI_AGENT_HOME (default ~/.local/share/pi-agent). Run as a normal user.
#
#   ./install.sh                 # run every stage
#   ./install.sh <stage>...      # run only the named stage(s), in order
#   ./install.sh shared-release VERSION  # verify and activate an official archive
#   ./install.sh shared-rollback         # activate the previous verified version
#   ./install.sh shared-recover          # resume an interrupted shared update
#   ./install.sh shared-prune [--dry-run] # remove the Runtime copies kept by earlier updates
#   PI_AGENT_SHARED_CHANNEL=official ./install.sh  # new home on the official Runtime
#   PI_AGENT_HOME=/custom ./install.sh
#
# Stages: preflight node fetch piweb clis shared paseo omnigent wire service
# Optional: antigravity. A fresh install runs it before `service`, unless it finds
# an agy or PI_AGENT_ANTIGRAVITY=skip; an existing one with PI_AGENT_ANTIGRAVITY=install.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$HERE/lib/common.sh"
# shellcheck source=lib/pins.sh
. "$HERE/lib/pins.sh"
# The saved port and the remote-access switch (`pi-agent port`, `pi-agent remote`): the same file the installed scripts read.
# shellcheck source=rootfs/bin/pi-agent-settings.sh
. "$HERE/rootfs/bin/pi-agent-settings.sh"

OS="$(pa_os)"; ARCH="$(pa_arch)"
[ "$ARCH" = unknown ] && die "unsupported CPU arch: $(uname -m)"

mkdirs() { mkdir -p "$PI_AGENT_HOME" "$PA_BIN_DIR" "$PA_DATA_DIR" "$PA_HOME_DIR" "$PA_LOG_DIR" "$PA_TMP_DIR" "$PA_PLUGINS_DIR" "$PA_CLIS_DIR"; }

# Host-name safety (docs/OPERATIONS-GOTCHAS.md section 13): two Omnigent hosts of
# one account that share a name take each other's registration -- and the
# conversations bound to it -- away on every reconnect. Two pieces keep that from
# happening here, both idempotent and neither able to fail the install:
#   * a plugin patch that refuses to start a host under a name already taken, and
#   * a unique default name ("<hostname> (pi-agent)") seeded into this install's
#     own host config when it has none.
# `fetch` applies the patch to a fresh plugin tree; `wire` applies it again (a
# no-op when present) and seeds the name, so an install that predates this
# release is covered by re-running `wire`. A skipped patch or a plain-hostname
# warning is shown as a warning, not as routine progress.
relay_helper_output() {
  local line
  while IFS= read -r line; do
    case "$line" in
      WARN:*)  warn "${line#WARN: }" ;;
      *WARN:*) warn "${line%%WARN: *}${line#*WARN: }" ;;
      *)       log "$line" ;;
    esac
  done
}
apply_host_name_guard() {
  local patch="$HERE/rootfs/bin/omnigent-plugin-host-name-guard-patch.mjs"
  [ -f "$patch" ] && [ -d "$PA_PLUGINS_DIR/pi-omnigent-plugin" ] || return 0
  PA_NODE "$patch" "$PA_PLUGINS_DIR/pi-omnigent-plugin" 2>&1 | relay_helper_output || true
}
# Pi's gateway models in Omnigent (docs/OPERATIONS-GOTCHAS.md section 21): the plugin patches
# the omnigent it has just installed, so the first host loads the patched module. Every platform;
# `fetch` and `wire` both apply it (a no-op when present), like the guard above.
apply_model_options_hook() {
  local patch="$HERE/rootfs/bin/omnigent-plugin-model-options-hook-patch.mjs"
  [ -f "$patch" ] && [ -d "$PA_PLUGINS_DIR/pi-omnigent-plugin" ] || return 0
  PA_NODE "$patch" "$PA_PLUGINS_DIR/pi-omnigent-plugin" 2>&1 | relay_helper_output || true
}
# Hard-linked managed Omnigent (docs/OPERATIONS-GOTCHAS.md section 22): plugin <= 0.3.34 installed
# its omnigent with uv's default Linux link mode, so every file is a hard link into the plugin's uv
# cache. Plugin 0.3.35 starts no host from such files and keeps an omnigent of the pinned version,
# so without this the host stays offline after the upgrade. `fetch` gives each file its own copy
# before it unpacks the new plugin; when that cannot be done the install stops there, with the old
# plugin and Pi Web still in place. macOS is skipped: uv clones there (one link per file), and its
# python3 can be an installer stub.
unshare_managed_omnigent() {
  case "$OS" in linux|wsl) ;; *) return 0 ;; esac
  local out rc=0
  out="$(python3 -I -B "$HERE/rootfs/bin/pi-agent-unshare-omnigent.py" "$PI_AGENT_HOME")" || rc=$?
  case "$out" in *'"status": "repaired"'*) log "managed omnigent: hard-linked files now have their own copies $out" ;; esac
  [ "$rc" -eq 0 ] || die "could not check or repair the plugin-managed omnigent (exit $rc): ${out:-no output} -- the old plugin and Pi Web are still in place; see docs/OPERATIONS-GOTCHAS.md section 22"
}
seed_host_name() {
  local tool="$HERE/rootfs/bin/pi-agent-host-name.mjs"
  [ -f "$tool" ] || return 0
  PA_NODE "$tool" seed 2>&1 | relay_helper_output || true
}

# ---------------------------------------------------------------- preflight ---
stage_preflight() {
  log "stage preflight — os=$OS arch=$ARCH home=$PI_AGENT_HOME"
  case "$OS" in
    linux|wsl)
      local need=""
      for c in curl git gpg jq ssh xz make g++ python3 flock tmux; do have "$c" || need="$need $c"; done
      if [ -z "$need" ]; then
        log "build prerequisites already present; skipping package install"
      elif have apt-get; then
        local pkgs="ca-certificates curl git gnupg jq openssh-client xz-utils build-essential python3 python3-venv python3-pip util-linux tmux procps"
        log "installing apt deps (sudo; missing:$need)"
        sudo apt-get update -qq
        # shellcheck disable=SC2086
        sudo apt-get install -y --no-install-recommends $pkgs
      elif have dnf; then
        sudo dnf install -y ca-certificates curl git gnupg2 jq openssh-clients xz @development-tools python3 python3-pip util-linux tmux procps-ng
      else
        die "no apt-get or dnf; install deps manually"
      fi ;;
    macos)
      # Deliberately NOT requiring Homebrew, nor the Command Line Tools. What this
      # installer runs on macOS either ships with the OS (curl, bsdtar -- which
      # reads .tar.xz through libarchive, so no xz binary is needed --,
      # /usr/bin/perl for the flock shim, and system Ruby/Fiddle for atomic
      # Node replacement) or is installed scoped under
      # $PI_AGENT_HOME (its own Node, the uv binary, uv's own CPython).
      #
      # Note what is NOT on that list: /usr/bin/git and /usr/bin/python3 exist on
      # every Mac, but without the Command Line Tools they are only stubs that
      # pop an installer dialog and fail. So `have python3` proves nothing, and
      # nothing here runs either of them -- except building pi-web from source,
      # which checks for the tools itself (stage_piweb).
      # If system Ruby/Fiddle or the no-replace operation is unavailable, the
      # Node stage fails closed before changing the existing prefix.
      local missing=""
      for c in curl tar; do have "$c" || missing="$missing $c"; done
      [ -n "$missing" ] && die "missing from this macOS install:$missing"
      # tmux is needed only by Omnigent's native Pi harness, which runs the Pi
      # TUI inside its own tmux server. The pkg bundles one (tools/bin/tmux, built
      # from source) and the wire stage installs it, so Homebrew is not consulted
      # then. A git-clone install has no bundled tmux: install it when brew
      # happens to be here, and otherwise carry on -- everything else works.
      #
      # flock is NOT installed from here any more: the wire stage puts a
      # /usr/bin/perl stand-in into $PA_BIN_DIR (rootfs/bin/flock), so Omnigent
      # connect works on a Mac with neither Homebrew nor the Command Line Tools.
      if [ -x "$HERE/tools/bin/tmux" ]; then
        log "using the bundled tmux (tools/bin/tmux); Homebrew not needed"
      elif ! have tmux; then
        local brew; if brew="$(pa_brew)"; then
          log "installing tmux via $brew (Omnigent's native Pi harness needs it)"
          "$brew" install tmux >/dev/null 2>&1 || warn "brew install tmux failed; native Pi sessions through Omnigent will not work"
        else
          warn "tmux is absent and Homebrew is not installed; Omnigent's native Pi harness will not work (everything else does)"
        fi
      fi ;;
    *) die "unsupported OS: $OS" ;;
  esac
  mkdirs
  log "preflight OK"
}

# --------------------------------------------------------------------- node ---
node_rename_noreplace() { /bin/bash "$HERE/lib/node-rename-noreplace.sh" "$1" "$2"; }
stage_node() (
  log "stage node — scoped Node v$PIN_NODE_VERSION"
  local nos narch target sha_var expected url old_stage node_sha receipt receipt_version receipt_target receipt_archive receipt_node receipt_extra had_node=0
  case "$OS" in macos) nos=darwin ;; linux|wsl) nos=linux ;; *) die "unsupported Node OS: $OS" ;; esac
  case "$ARCH" in x64|arm64) narch="$ARCH" ;; *) die "unsupported Node arch: $ARCH" ;; esac
  target="${nos}_${narch}"; sha_var="PIN_NODE_SHA256_${target}"; expected="${!sha_var:-}"
  [ "${#expected}" -eq 64 ] || die "missing Node SHA-256 for $target"
  case "$expected" in *[!0-9a-f]*) die "invalid Node SHA-256 for $target" ;; esac
  url="${PIN_NODE_BASE_URL}/node-v${PIN_NODE_VERSION}-${nos}-${narch}.tar.xz"
  mkdir -p "$PI_AGENT_HOME"
  lock="$PI_AGENT_HOME/.node-install.lock"
  mkdir -m 700 "$lock" 2>/dev/null || die "another Node install is running or needs attention: $lock (when none is running, docs/NODE-INSTALL-RECOVERY.md says what to check)"
  receipt="$PA_NODE_DIR/.pi-agent-node-receipt"
  # What the clean-up below reads is not `local`: macOS's bash 3.2 can drop a function's locals before it runs an
  # EXIT trap. Nothing leaks out, because this whole function is a subshell. The same goes for `lock`.
  stage=""; backup="$PI_AGENT_HOME/.node-previous"; moved=0; committed=0; keep_lock=0; backup_reserved=0
  cleanup_node_stage() {
    if [ "$moved" = 1 ] && [ "$committed" = 0 ]; then
      if [ ! -e "$backup/node" ] && [ ! -L "$backup/node" ] &&
         { [ -e "$PA_NODE_DIR" ] || [ -L "$PA_NODE_DIR" ]; }; then
        moved=0
      elif node_rename_noreplace "$backup/node" "$PA_NODE_DIR"; then
        moved=0
      else
        keep_lock=1
        warn "Node update needs attention; inspect $backup and $PA_NODE_DIR, then $lock"
      fi
    fi
    if [ "$backup_reserved" = 1 ] && [ "$moved" = 0 ] && [ "$committed" = 0 ]; then
      rmdir "$backup" 2>/dev/null || keep_lock=1
    fi
    if [ -n "$stage" ] && [ "$keep_lock" = 0 ]; then rm -rf "$stage"; fi
    if [ "$keep_lock" = 0 ]; then rmdir "$lock" 2>/dev/null || true; fi
  }
  trap cleanup_node_stage EXIT
  trap 'exit 1' HUP INT TERM
  # Older installers may have retained a prior prefix in staging. Never discard
  # or bypass it, even if an operator has already removed a stale lock.
  for old_stage in "$PI_AGENT_HOME"/.node-stage.*/previous; do
    if [ -e "$old_stage" ] || [ -L "$old_stage" ]; then
      die "unfinished prior Node update; inspect retained prefix at $old_stage"
    fi
  done
  # A prior scoped Node is reused without executing it only when the receipt
  # matches this exact official archive and the installed binary's current hash.
  # This receipt does not validate npm, other installed files, or later changes.
  # Installs made by 0.2.17 or earlier have no receipt. They are refreshed once
  # after verification, unless node_replaceable (below) finds something foreign.
  if [ -f "$receipt" ] && [ ! -L "$receipt" ] &&
     [ -f "$PA_NODE_DIR/bin/node" ] && [ ! -L "$PA_NODE_DIR/bin/node" ] && [ -x "$PA_NODE_DIR/bin/node" ] &&
     [ -e "$PA_NODE_DIR/bin/npm" ]; then
    receipt_version=""; receipt_target=""; receipt_archive=""; receipt_node=""; receipt_extra=""
    read -r receipt_version receipt_target receipt_archive receipt_node receipt_extra < "$receipt" || true
    if [ "$receipt_version" = "$PIN_NODE_VERSION" ] && [ "$receipt_target" = "$target" ] &&
       [ "$receipt_archive" = "$expected" ] && [ "${#receipt_node}" -eq 64 ] && [ -z "$receipt_extra" ]; then
      case "$receipt_node" in *[!0-9a-f]*) ;; *)
        if [ "$(sha256_of "$PA_NODE_DIR/bin/node")" = "$receipt_node" ]; then
          log "node already present (binary receipt matched; other files not checked)"; return 0
        fi ;;
      esac
    fi
  fi
  # What Node's own archive does not put into the prefix, one path per line: tools
  # from `npm install -g` or `corepack enable`, which land here because this Node
  # is first on the agents' PATH, and links that keep it from moving as one piece.
  node_foreign_items() {
    local item
    for item in "$PA_NODE_DIR" "$PA_NODE_DIR/bin" "$PA_NODE_DIR/lib" "$PA_NODE_DIR/lib/node_modules"; do
      if [ -L "$item" ]; then printf '%s\n' "$item"; fi
    done
    for item in "$PA_NODE_DIR"/bin/* "$PA_NODE_DIR"/bin/.[!.]* "$PA_NODE_DIR"/bin/..?*; do
      case "${item##*/}" in node|npm|npx|corepack) continue ;; esac
      if [ -e "$item" ] || [ -L "$item" ]; then printf '%s\n' "$item"; fi
    done
    for item in "$PA_NODE_DIR"/lib/node_modules/* "$PA_NODE_DIR"/lib/node_modules/.[!.]* "$PA_NODE_DIR"/lib/node_modules/..?*; do
      case "${item##*/}" in npm|corepack) [ -L "$item" ] || continue ;; esac
      if [ -e "$item" ] || [ -L "$item" ]; then printf '%s\n' "$item"; fi
    done
  }
  # A prefix that holds something foreign is never replaced. When it has no receipt
  # and its Node is the pinned version, it stays in use, as 0.2.17 left it: the
  # later stages need that Node, not the replacement, and an upgrade must not stop
  # half-way over somebody's `npm install -g`. In every other case stop here.
  node_replaceable() {
    local foreign
    foreign="$(node_foreign_items)"
    [ -n "$foreign" ] || return 0
    if [ ! -e "$receipt" ] && [ ! -L "$receipt" ] && [ -e "$PA_NODE_DIR/bin/npm" ] && [ -x "$PA_NODE_DIR/bin/node" ] &&
       [ "$("$PA_NODE_DIR/bin/node" --version 2>/dev/null)" = "v$PIN_NODE_VERSION" ]; then
      warn "keeping the Node v$PIN_NODE_VERSION that is already in $PA_NODE_DIR. It was not checked against Node's published SHA-256, and it is not replaced by a checked copy because the folder also holds:
$foreign
Nothing else changes. To get the checked copy later, move those out and run ./install.sh node (docs/NODE-INSTALL-RECOVERY.md)"
      return 1
    fi
    die "Node in $PA_NODE_DIR has to be replaced by v$PIN_NODE_VERSION, but the folder also holds things that are not Node's own:
$foreign
Move them out of the folder and run the installer again. Pi Agent's own Claude Code and Codex run from $PA_CLIS_DIR, not from here (docs/NODE-INSTALL-RECOVERY.md)"
  }
  if [ -e "$PA_NODE_DIR" ] || [ -L "$PA_NODE_DIR" ]; then had_node=1; fi
  node_replaceable || return 0
  if [ -e "$backup" ] || [ -L "$backup" ]; then
    die "the Node prefix from an earlier update is still at $backup, where this one has to go. When Pi Agent works and nothing of yours is in there, delete it and run the installer again: rm -rf '$backup' (docs/NODE-INSTALL-RECOVERY.md)"
  fi
  stage="$(mktemp -d "$PI_AGENT_HOME/.node-stage.XXXXXX")" || die "could not create Node staging directory"
  fetch_verify "$url" "$expected" "$stage/node.tar.xz"
  mkdir -p "$stage/new" || die "could not create Node extraction directory"
  # -xf, not -xJf: both GNU tar and macOS bsdtar detect xz themselves, and
  # macOS has no xz binary for GNU tar's -J to shell out to.
  tar -xf "$stage/node.tar.xz" --strip-components=1 -C "$stage/new" || die "node extraction failed"
  [ -f "$stage/new/bin/node" ] && [ ! -L "$stage/new/bin/node" ] && [ -x "$stage/new/bin/node" ] &&
    [ -e "$stage/new/bin/npm" ] || die "node archive is incomplete"
  [ "$("$stage/new/bin/node" --version 2>/dev/null)" = "v$PIN_NODE_VERSION" ] || die "scoped node verify failed"
  node_sha="$(sha256_of "$stage/new/bin/node")" || die "could not hash staged Node"
  printf '%s %s %s %s\n' "$PIN_NODE_VERSION" "$target" "$expected" "$node_sha" > "$stage/new/.pi-agent-node-receipt" || die "could not write Node receipt"
  # Test both collision refusal and an actual move in the target filesystem.
  # This rejects missing runtimes and filesystems that do not honor no-replace.
  mkdir "$stage/probe-source" "$stage/probe-existing" || die "cannot create atomic rename probe"
  if node_rename_noreplace "$stage/probe-source" "$stage/probe-existing" 2>/dev/null; then
    die "atomic rename did not refuse an existing destination"
  fi
  [ -d "$stage/probe-source" ] && [ -d "$stage/probe-existing" ] || die "atomic rename collision probe changed its inputs"
  ln -s probe-existing "$stage/probe-link" || die "cannot create atomic rename symlink probe"
  if node_rename_noreplace "$stage/probe-source" "$stage/probe-link" 2>/dev/null; then
    die "atomic rename did not refuse an existing symlink"
  fi
  [ -d "$stage/probe-source" ] && [ -L "$stage/probe-link" ] || die "atomic rename symlink probe changed its inputs"
  node_rename_noreplace "$stage/probe-source" "$stage/probe-moved" || die "atomic no-replace rename unavailable"
  [ -d "$stage/probe-moved" ] && [ ! -e "$stage/probe-source" ] || die "atomic rename move probe failed"
  if [ "$had_node" = 1 ]; then
    [ -e "$PA_NODE_DIR" ] || [ -L "$PA_NODE_DIR" ] || die "existing Node prefix disappeared; inspect before replacement"
    mkdir -m 700 "$backup" || die "could not reserve previous Node prefix location"
    backup_reserved=1
    warn "the installer lock cannot stop other programs writing to the Node prefix; stop those programs before updating"
    # Again, immediately before moving the prefix: non-cooperating writers are
    # not locked, so even this second look cannot stop later changes.
    node_replaceable || return 0
    moved=1
    node_rename_noreplace "$PA_NODE_DIR" "$backup/node" || die "could not preserve previous Node"
  fi
  node_rename_noreplace "$stage/new" "$PA_NODE_DIR" || die "could not activate verified Node"
  committed=1
  if [ "$moved" = 1 ]; then
    warn "previous Node prefix retained at $backup/node (about 200 MB); its tools and files are not added to the active prefix or PATH. Once Pi Agent works you can delete it: rm -rf '$backup'"
  fi
  log "node v$PIN_NODE_VERSION installed from SHA-256 verified archive"
)

# -------------------------------------------------------------------- fetch ---
# Download + verify both plugin tarballs (the omnigent one carries the pi-web
# settings patch) and extract them to the plugins dir.
stage_fetch() {
  log "stage fetch — plugins"
  unshare_managed_omnigent
  mkdir -p "$PA_PLUGINS_DIR" "$PA_TMP_DIR"
  local ot="$PA_TMP_DIR/omnigent-plugin.tgz" pt="$PA_TMP_DIR/paseo-plugin.tgz"
  fetch_verify "$PIN_OMNIGENT_PLUGIN_TGZ" "$PIN_OMNIGENT_PLUGIN_SHA256" "$ot"
  rm -rf "$PA_PLUGINS_DIR/pi-omnigent-plugin"; mkdir -p "$PA_PLUGINS_DIR/pi-omnigent-plugin"
  tar xzf "$ot" --strip-components=1 -C "$PA_PLUGINS_DIR/pi-omnigent-plugin"
  PA_NODE -e 'const p=require(process.argv[1]); if(p.name!=="@woowtech/pi-omnigent-plugin"||p.version!==process.argv[2]) throw Error("unexpected omnigent plugin "+p.name+"@"+p.version)' \
    "$PA_PLUGINS_DIR/pi-omnigent-plugin/package.json" "$PIN_OMNIGENT_PLUGIN_VERSION"
  fetch_verify "$PIN_PASEO_PLUGIN_TGZ" "$PIN_PASEO_PLUGIN_SHA256" "$pt"
  rm -rf "$PA_PLUGINS_DIR/pi-paseo-plugin"; mkdir -p "$PA_PLUGINS_DIR/pi-paseo-plugin"
  tar xzf "$pt" --strip-components=1 -C "$PA_PLUGINS_DIR/pi-paseo-plugin"
  PA_NODE -e 'const p=require(process.argv[1]); if(p.name!=="@woowtech/pi-paseo"||p.version!==process.argv[2]) throw Error("unexpected paseo plugin "+p.name+"@"+p.version)' \
    "$PA_PLUGINS_DIR/pi-paseo-plugin/package.json" "$PIN_PASEO_PLUGIN_VERSION"
  # verify the pi-web settings patch checksum (the thing that adds the tabs)
  local patch="$PA_PLUGINS_DIR/pi-omnigent-plugin/integrations/pi-web/combined.adapter.patch"
  [ -f "$patch" ] || die "combined.adapter.patch missing in omnigent plugin"
  local got; got="$(sha256_of "$patch")"
  [ "$got" = "$PIN_OMNIGENT_UI_SHA256" ] || die "combined.adapter.patch sha256 mismatch: $got"
  rm -f "$ot" "$pt"
  # macOS: the plugin refuses every non-Linux platform before it discovers
  # anything, so the Omnigent tab can never leave DEPENDENCIES_MISSING. Applied
  # here, right after extraction, because re-running this stage replaces the
  # source. Version-gated and never fatal -- see the script's header, and
  # docs/MACOS.md for what was measured on-device.
  if [ "$OS" = macos ] && [ -f "$HERE/rootfs/bin/omnigent-plugin-darwin-patch.mjs" ]; then
    PA_NODE "$HERE/rootfs/bin/omnigent-plugin-darwin-patch.mjs" "$PA_PLUGINS_DIR/pi-omnigent-plugin" \
      2>&1 | while IFS= read -r line; do log "$line"; done || true
  fi
  # Every platform: refuse to start a host under a name another host of the
  # account already holds (see apply_host_name_guard above). Applied again by
  # `wire` for installs that were fetched before this existed.
  apply_host_name_guard
  # Every platform: patch the omnigent the plugin installs at the moment it installs it
  # (see apply_model_options_hook above). Applied again by `wire`, like the guard.
  apply_model_options_hook
  log "fetch OK (plugins verified, settings patch verified)"
}

# -------------------------------------------------------------------- shared ---
# The bundle is immutable application code, not a user package installation.
# npm postinstall is disabled: registration happens under the provider HOME at boot.
shared_installer() {
  PA_NODE "$HERE/lib/shared-runtime.mjs" "$@" "$PIN_SHARED_RUNTIME_VERSION" "$PIN_SHARED_RUNTIME_SHA256" "$PIN_SHARED_RUNTIME_TGZ"
}

# Official releases of the shared Runtime. lib/shared-releases.json in this
# checkout is the trust root: it names each release's sha256 and source commit.
SHARED_RELEASE_BASE=https://github.com/WOOWTECH/pi-agent-shared-runtime/releases/download
shared_installed_version() {
  if [ -f "$PA_SHARED_RUNTIME_DIR/package.json" ]; then
    PA_NODE -p 'require(process.argv[1]).version' "$PA_SHARED_RUNTIME_DIR/package.json"
  fi
}
shared_is_stable() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

# shared_release VERSION -- verify and activate an official release.
# The archive comes from PI_AGENT_ASSET_CACHE when that holds it (with or without
# a reviewed manifest.json), otherwise it is downloaded from the GitHub release.
# Either way fetch_verify checks its sha256 against the catalog, and the
# manifest the Runtime installer reads is written from the catalog row.
shared_release() {
  local version="$1" sha="" file dir installed rc=0
  if shared_is_stable "$version"; then
    sha="$(PA_NODE -e 'const r=require(process.argv[1]).releases.filter(x=>x.version===process.argv[2]); if(r.length===1) console.log(r[0].sha256)' "$HERE/lib/shared-releases.json" "$version")"
  fi
  [ -n "$sha" ] || die "no reviewed official shared runtime release $version in lib/shared-releases.json"
  installed="$(shared_installed_version)"
  if [ -n "$installed" ] && ! shared_is_stable "$installed"; then
    die "this installation uses the bundled shared runtime $installed; install the official channel in a separate PI_AGENT_HOME (README.md, Official shared Runtime)"
  fi
  if [ -n "${PI_AGENT_ASSET_CACHE:-}" ] && [ -f "$PI_AGENT_ASSET_CACHE/manifest.json" ]; then
    shared_installer release "$version"
    return
  fi
  file="woowtech-pi-agent-shared-runtime-$version.tgz"
  mkdir -p "$PA_TMP_DIR"
  dir="$(mktemp -d "$PA_TMP_DIR/shared-release-$version.XXXXXXXX")"
  ( fetch_verify "$SHARED_RELEASE_BASE/v$version/$file" "$sha" "$dir/$file" ) || { rm -rf "$dir"; exit 1; }
  PA_NODE -e '
    const fs = require("fs"), [catalog, version, file, out, base] = process.argv.slice(1);
    const row = require(catalog).releases.find(r => r.version === version);
    const item = { name: "@woowtech/pi-agent-shared-runtime", file, version, sha256: row.sha256,
      sourceCommit: row.sourceCommit, status: "verified GitHub release asset",
      releaseURL: base + "/v" + version + "/" + file, published: true };
    fs.writeFileSync(out, JSON.stringify({ schema: 1, artifacts: [item] }), { flag: "wx", mode: 0o600 });
  ' "$HERE/lib/shared-releases.json" "$version" "$file" "$dir/manifest.json" "$SHARED_RELEASE_BASE" || { rm -rf "$dir"; exit 1; }
  PI_AGENT_SHARED_RELEASE_DIR="$dir" shared_installer release "$version" || rc=$?
  rm -rf "$dir"
  [ "$rc" -eq 0 ] || exit "$rc"
}

# An installation already on the official channel: verify it read-only. Only
# a repair or a helper upgrade needs the archive (status 3 from the verifier).
shared_verify_or_release() {
  local rc=0
  shared_installer verify "$1" || rc=$?
  case "$rc" in
    0) ;;
    3) log "official shared runtime $1 needs its verified archive"; shared_release "$1" ;;
    *) exit "$rc" ;;
  esac
}

# The npm cache of the shared stage: a prepared one named by PI_AGENT_NPM_CACHE (absolute), as for the official
# channel, else the installation's own. Any inherited npm_config_cache spelling is dropped first.
shared_npm_ci() {
  local name cache="${PI_AGENT_NPM_CACHE:-$PA_TMP_DIR/npm-cache}"
  case "$cache" in /*) ;; *) die "PI_AGENT_NPM_CACHE must be an absolute path" ;; esac
  mkdir -p "$cache"
  (
    for name in $(env | sed -n 's/^\([Nn][Pp][Mm]_[Cc][Oo][Nn][Ff][Ii][Gg]_[Cc][Aa][Cc][Hh][Ee]\)=.*/\1/p'); do unset "$name"; done
    export npm_config_cache="$cache" npm_config_update_notifier=false
    PA_NPM ci --prefix "$1" --omit=dev --legacy-peer-deps --ignore-scripts --no-audit --no-fund
  )
}

stage_shared() {
  local archive="$PA_TMP_DIR/shared-runtime.tgz" staged="$PI_AGENT_HOME/.shared-runtime-new" previous="$PI_AGENT_HOME/.shared-runtime-old"
  local marker="$PI_AGENT_HOME/.shared-runtime-update" channel="${PI_AGENT_SHARED_CHANNEL:-}"
  local occupied installed
  case "$channel" in ''|official) ;; *) die "PI_AGENT_SHARED_CHANNEL must be official or unset" ;; esac
  for occupied in "$staged" "$previous"; do
    [ ! -e "$occupied" ] && [ ! -L "$occupied" ] || die "unfinished shared runtime update; inspect $occupied"
  done
  [ ! -e "$marker" ] && [ ! -L "$marker" ] \
    || die "unfinished shared runtime update; run ./install.sh shared-recover (README.md, Upgrade, rollback, recovery), or inspect $marker"
  installed="$(shared_installed_version)"
  if [ -n "$installed" ] && shared_is_stable "$installed"; then
    log "stage shared — official shared runtime $installed"
    shared_verify_or_release "$installed"
    return
  fi
  if [ "$channel" = official ]; then
    [ -z "$installed" ] || die "this installation uses the bundled shared runtime $installed; install the official channel in a separate PI_AGENT_HOME (README.md, Official shared Runtime)"
    installed="$(PA_NODE -p 'require(process.argv[1]).releases.at(-1).version' "$HERE/lib/shared-releases.json")"
    log "stage shared — official shared runtime $installed (PI_AGENT_SHARED_CHANNEL=official)"
    shared_release "$installed"
    return
  fi
  log "stage shared — shared runtime $PIN_SHARED_RUNTIME_VERSION"
  mkdir -p "$PA_TMP_DIR"
  mkdir "$staged"
  if [ -e "$marker" ] || [ -L "$marker" ]; then
    rmdir "$staged"
    die "another shared-runtime update is running"
  fi
  # Recheck the lane once staged prevents a formal update from beginning.
  installed="$(shared_installed_version)"
  if [ -n "$installed" ] && shared_is_stable "$installed"; then
    rmdir "$staged"
    shared_verify_or_release "$installed"
    return
  fi
  fetch_verify "$PIN_SHARED_RUNTIME_TGZ" "$PIN_SHARED_RUNTIME_SHA256" "$archive"
  tar xzf "$archive" --strip-components=1 -C "$staged"
  PA_NODE -e 'const p=require(process.argv[1]); if(p.name!=="@woowtech/pi-agent-shared-runtime"||p.version!==process.argv[2]) throw Error("unexpected shared runtime")' "$staged/package.json" "$PIN_SHARED_RUNTIME_VERSION"
  # The installation's own npm cache, as for the official channel (lib/shared-runtime.mjs): never the
  # user's ~/.npm, and not an npm_config_cache inherited from the caller's environment either.
  shared_npm_ci "$staged"
  [ -f "$staged/src/distribution.mjs" ] || die "shared distribution adapter missing"
  # Provider launchers can filter the environment. Keep SDK discovery local to
  # this install even when PI_SHARED_SDK_ROOT is not inherited by an MCP child.
  local sdk="$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web/node_modules/@earendil-works/pi-coding-agent"
  [ -f "$sdk/package.json" ] || die "install the pinned Pi Web stage before shared runtime"
  mkdir -p "$staged/node_modules/@earendil-works"
  ln -s "$sdk" "$staged/node_modules/@earendil-works/pi-coding-agent"
  [ ! -e "$PA_SHARED_RUNTIME_DIR" ] || mv "$PA_SHARED_RUNTIME_DIR" "$previous"
  mv "$staged" "$PA_SHARED_RUNTIME_DIR"
  rm -rf "$previous"
  rm -f "$archive"
  log "shared runtime installed; existing package choices are preserved at startup"
}

# -------------------------------------------------------------------- piweb ---
# Build pi-web from the pinned source commit with the Omnigent/Paseo settings
# patch applied, then apply the CJK path-corruption patch. This is the heaviest
# step and the one that must be proven native.
# Steps that must run whatever produced the pi-web tree -- a source build or a
# prebuilt artifact. The CJK patch in particular is a data-loss fix, so an
# artifact path that skipped it would silently reintroduce the corruption.
piweb_postbuild() {
  local w="$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web"
  # CJK path patch against the installed pi-coding-agent tool layer. Idempotent:
  # the patcher marks what it edits and skips anything already marked, so
  # running it over an artifact that was patched at build time is safe. Pi SDK
  # 1.11 (Pi Web 0.25.0) has the fix itself: the patcher recognises that file,
  # leaves it as it is and says so in one line ("upstream already fixed").
  # Up to 0.2.24 a failure of the patcher was not noticed (`... && log` under
  # set -e); an unrecognised shape now stops the stage, as the patcher's own
  # header always meant: a refactor upstream must not drop the fix silently.
  if [ -f "$HERE/rootfs/bin/fix-unicode-space-paths.mjs" ]; then
    # No mapfile here: macOS ships bash 3.2, which does not have it. find | xargs
    # carries the same NUL-delimited list to the patcher on both platforms.
    local found cjk_out cjk_rc=0
    found="$(find "$w" -path '*@earendil-works/*/dist/*/tools/path-utils.js' -print 2>/dev/null | wc -l | tr -d ' ')"
    if [ "${found:-0}" -ge 1 ]; then
      cjk_out="$(find "$w" -path '*@earendil-works/*/dist/*/tools/path-utils.js' -print0 2>/dev/null \
        | xargs -0 "$PA_NODE_DIR/bin/node" "$HERE/rootfs/bin/fix-unicode-space-paths.mjs" 2>&1)" || cjk_rc=$?
      printf '%s\n' "$cjk_out" | while IFS= read -r line; do log "$line"; done
      [ "$cjk_rc" -eq 0 ] || die "CJK path patch failed on $found file(s) (exit $cjk_rc): an SDK path-utils.js has a shape the patcher does not know; re-verify the fix (rootfs/bin/fix-unicode-space-paths.mjs) before installing this tree"
      case "$cjk_out" in
        *"upstream already fixed"*) log "CJK path patch: the installed Pi SDK already keeps U+3000 and other Unicode spaces as written ($found file(s) checked)" ;;
        *) log "CJK path patch applied ($found file(s))" ;;
      esac
    else
      warn "CJK path-utils.js not found; skipping CJK patch (upstream layout may have changed)"
    fi
  fi
  # node-pty load assertion. On the artifact path this is also the check that the
  # tree was built for THIS platform: a foreign native build fails to load here.
  PA_NODE -e 'const p=require(process.argv[1]); if(typeof p.spawn!=="function") throw Error("node-pty has no spawn()"); console.log("node-pty OK")' \
    "$w/node_modules/node-pty" || warn "node-pty check failed (browser terminal may not work)"
  log "piweb OK"
}

# Install a prebuilt pi-web tree instead of building one. Returns 1 when no
# artifact was requested, so the caller falls through to the source build.
#
# Building pi-web from source takes ~15 minutes and needs a full toolchain --
# acceptable for the engineer track, not for someone running an installer they
# downloaded. CI publishes the finished tree per platform; this consumes it.
piweb_from_artifact() {
  local art="${PI_AGENT_PIWEB_ARTIFACT:-}"
  [ -n "$art" ] || return 1

  local want_os="$OS"; [ "$want_os" = wsl ] && want_os=linux
  local tarball="$PA_TMP_DIR/piweb-artifact.tar.gz"
  mkdir -p "$PA_TMP_DIR"

  case "$art" in
    http://*|https://*)
      # A tree built for another platform cannot work here: node_modules holds
      # native builds (node-pty). Catch it by name before downloading 300 MB.
      case "$art" in
        *"-${want_os}-${ARCH}.tar.gz") : ;;
        *) die "artifact $(basename "$art") is not for ${want_os}-${ARCH}" ;;
      esac
      log "downloading prebuilt pi-web: $art"
      curl -fSL --retry 5 --retry-all-errors "$art" -o "$tarball" || die "could not download $art"
      # Prefer a published checksum; accept an explicit one; refuse silence.
      local sha="${PI_AGENT_PIWEB_ARTIFACT_SHA256:-}"
      if [ -z "$sha" ]; then
        sha="$(curl -fsSL --retry 3 "${art}.sha256" 2>/dev/null | awk '{print $1}' || true)"
      fi
      [ -n "$sha" ] || die "no checksum for $art — publish <asset>.sha256 or set PI_AGENT_PIWEB_ARTIFACT_SHA256"
      local got; got="$(sha256_of "$tarball")"
      [ "$got" = "$sha" ] || die "prebuilt pi-web checksum mismatch: expected $sha got $got"
      log "checksum verified"
      ;;
    *)
      [ -f "$art" ] || die "prebuilt pi-web not found: $art"
      case "$(basename "$art")" in
        *"-${want_os}-${ARCH}.tar.gz") : ;;
        *) warn "artifact $(basename "$art") is not named for ${want_os}-${ARCH}; continuing because it is a local file" ;;
      esac
      tarball="$art"
      ;;
  esac

  log "installing prebuilt pi-web (no build, no toolchain)"
  # Check the candidate before replacing an existing installation. A published
  # checksum alone cannot detect a tree from an older native/plugin release.
  local staged="$PA_TMP_DIR/piweb-artifact-staged"
  rm -rf "$staged"; mkdir -p "$staged"
  tar xzf "$tarball" -C "$staged"
  PA_NODE "$HERE/lib/artifact-manifest.mjs" verify "$staged" "$HERE" "$want_os" "$ARCH" \
    "$PIN_PI_WEB_VERSION" "$PIN_PI_WEB_REF" "$PIN_PIWEB_ADAPTER_SHA256" \
    || die "prebuilt Pi Web release binding failed; existing pi-web retained"
  rm -rf "$PA_PIWEB_DIR"
  mv "$staged" "$PA_PIWEB_DIR"
  [ "$tarball" = "$PA_TMP_DIR/piweb-artifact.tar.gz" ] && rm -f "$tarball"

  # The same assertion the source build makes: the settings routes must exist,
  # or the Omnigent/Paseo tabs silently will not be there. Next 16.5 (Pi Web
  # 0.25.0 and 0.26.1) keeps the .next/server/app/** layout of 16.4 (checked on
  # the 0.2.25 build). server/preview-props.json must be there too: next build
  # writes it, and pi-web-rotate-preview.mjs (pi-web-start.sh) refuses to start
  # without it. (Pi Web 0.25.0 also refused, in bin/rotate-preview-secrets.js;
  # 0.26.1 removed that script and drops the x-prerender-revalidate header in
  # bin/next-server.js instead, upstream #2381.)
  local w="$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web"
  for f in .next/BUILD_ID .next/server/app/omnigent/page.js .next/server/app/paseo/setup/page.js .next/server/app/api/omnigent/route.js .next/server/app/ai-accounts/route.js .next/server/app/api/ai-accounts/route.js .next/server/preview-props.json .next/prerender-manifest.json; do
    [ -e "$w/$f" ] || die "prebuilt pi-web is missing $f — rebuild the artifact"
  done
  log "prebuilt pi-web installed"
  return 0
}

stage_piweb() {
  if piweb_from_artifact; then
    piweb_postbuild
    return 0
  fi
  log "stage piweb — build pi-web $PIN_PI_WEB_VERSION @ ${PIN_PI_WEB_REF:0:12} + settings patch"
  [ -f "$PA_PLUGINS_DIR/pi-omnigent-plugin/integrations/pi-web/combined.adapter.patch" ] || die "run 'fetch' first (settings patch not present)"
  # The plugin's combined adapter is made for Pi Web 0.25.0; the kit carries the same adapter made again on the pinned
  # Pi Web (lib/pins.sh PIN_PIWEB_ADAPTER_PATCH) until an Omnigent plugin release carries it.
  local patch="$HERE/$PIN_PIWEB_ADAPTER_PATCH"
  [ -f "$patch" ] || die "$PIN_PIWEB_ADAPTER_PATCH is missing from $HERE"
  [ "$(sha256_of "$patch")" = "$PIN_PIWEB_ADAPTER_SHA256" ] || die "$PIN_PIWEB_ADAPTER_PATCH sha256 differs from PIN_PIWEB_ADAPTER_SHA256"
  # Native's own patch on top of the combined adapter: Settings › AI 帳號 (docs/AI-ACCOUNTS.md).
  local ai_patch="$HERE/rootfs/pi-web/native-ai-accounts.patch"
  [ -f "$ai_patch" ] || die "rootfs/pi-web/native-ai-accounts.patch is missing from $HERE"
  [ "$(sha256_of "$ai_patch")" = "$PIN_AI_ACCOUNTS_PATCH_SHA256" ] || die "native-ai-accounts.patch sha256 differs from PIN_AI_ACCOUNTS_PATCH_SHA256"
  # The source build needs git and a compiler. On macOS both come only with the
  # Command Line Tools; without them /usr/bin/git is a stub that opens an
  # installer dialog and fails, which reads as a broken install. Say so plainly.
  if [ "$OS" = macos ] && ! xcode-select -p >/dev/null 2>&1; then
    die "building pi-web from source needs the Xcode Command Line Tools (xcode-select --install), or set PI_AGENT_PIWEB_ARTIFACT to a prebuilt tree"
  fi
  local src="$PA_TMP_DIR/piweb-src"
  rm -rf "$src"; mkdir -p "$src"
  ( cd "$src"
    export PATH="$PA_NODE_DIR/bin:$PATH"   # every `env node` (shebangs, next workers) must be the scoped node
    git init -q
    git fetch --depth=1 "$PIN_PI_WEB_REPO" "$PIN_PI_WEB_REF"
    git checkout --detach -q FETCH_HEAD
    [ "$(git rev-parse HEAD)" = "$PIN_PI_WEB_REF" ] || die "pi-web ref mismatch"
    git apply --check "$patch" || die "settings patch does not apply to this pi-web ref"
    git apply "$patch"
    git apply --check "$ai_patch" || die "AI accounts patch does not apply on top of the settings patch"
    git apply "$ai_patch"
    log "patch applied; npm ci (dev) — this pulls the toolchain, a few minutes"
    NODE_ENV=development PA_NPM ci --include=dev --no-audit --no-fund
    # CIRCLE_NODE_TOTAL is what Next.js sizes its static-generation worker pool
    # from, and the heap cap keeps one worker from ballooning. Both are derived
    # from the host's RAM: the default behaviour is tuned for CI machines and
    # will swap an 8 GB laptop into the ground.
    local workers heap; workers="$(pa_build_workers)"; heap="$(pa_build_heap_mib)"
    log "npm run build (Next.js) — $workers worker(s), ${heap}MiB heap cap (host has $(pa_ram_mib)MiB RAM)"
    NEXT_TELEMETRY_DISABLED=1 CIRCLE_NODE_TOTAL="$workers" \
      NODE_OPTIONS="--max-old-space-size=$heap" PA_NPM run build
    # Next 16.5 (Pi Web 0.25.0, 0.26.1) keeps the .next/server/app/** layout of 16.4. The two preview-mode files are
    # what pi-web-rotate-preview.mjs rewrites at every start (a second layer since Pi Web 0.26.1, whose
    # bin/next-server.js drops the x-prerender-revalidate header); the helper refuses to start without
    # server/preview-props.json, so a build without it is stopped here and not at the first start.
    for f in .next/BUILD_ID .next/server/app/omnigent/page.js .next/server/app/paseo/setup/page.js .next/server/app/api/omnigent/route.js .next/server/app/ai-accounts/route.js .next/server/app/api/ai-accounts/route.js .next/server/preview-props.json .next/prerender-manifest.json; do
      [ -e "$f" ] || die "expected built artifact missing: $f (settings routes did not compile)"
    done
    log "settings routes compiled (omnigent + paseo pages present)"
    PA_NPM prune --omit=dev --ignore-scripts
    # Next.js leaves its build cache in .next/cache -- 611 MB of a 1.2 GB tree
    # measured on macOS, and never read at runtime (pi-web serves fine without
    # it, verified). The reference container image drops it for the same reason;
    # this installer did not, so every install carried it. Halves the install,
    # and halves the prebuilt artifact built from it.
    rm -rf .next/cache .next/trace
  )
  # install the built tree as @agegr/pi-web under piweb/lib/node_modules. No piweb/bin/pi-web link to pi-web.js
  # any more (up to 0.2.24 there was one, used by nothing): it was a way to Pi Web 0.25.0's `pi-web update` around
  # the wrapper of the wire stage ($PA_BIN_DIR/pi-web), which refuses it.
  rm -rf "$PA_PIWEB_DIR"; mkdir -p "$PA_PIWEB_DIR/lib/node_modules/@agegr"
  mv "$src" "$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web"
  local artifact_os="$OS"; [ "$artifact_os" = wsl ] && artifact_os=linux
  PA_NODE "$HERE/lib/artifact-manifest.mjs" write "$PA_PIWEB_DIR" "$HERE" "$artifact_os" "$ARCH" \
    "$PIN_PI_WEB_VERSION" "$PIN_PI_WEB_REF" "$PIN_PIWEB_ADAPTER_SHA256"
  piweb_postbuild
}

# --------------------------------------------------------------------- clis ---
stage_clis() {
  log "stage clis — claude $PIN_CLAUDE_VERSION + codex $PIN_CODEX_VERSION"
  mkdir -p "$PA_CLIS_DIR/claude" "$PA_CLIS_DIR/codex"
  PA_NPM install --prefix "$PA_CLIS_DIR/claude" --no-audit --no-fund "@anthropic-ai/claude-code@$PIN_CLAUDE_VERSION"
  PA_NPM install --prefix "$PA_CLIS_DIR/codex"  --no-audit --no-fund "@openai/codex@$PIN_CODEX_VERSION"
  # drop musl SDK copies on glibc linux (keep glibc), best-effort
  if [ "$OS" != macos ]; then
    find "$PA_CLIS_DIR" -maxdepth 6 -type d -name '*-linux-*-musl' -prune -exec rm -rf {} + 2>/dev/null || true
  fi
  [ -x "$PA_CLIS_DIR/claude/node_modules/.bin/claude" ] || die "claude bin not installed"
  [ -x "$PA_CLIS_DIR/codex/node_modules/.bin/codex" ]   || die "codex bin not installed"
  log "clis OK"
}

# Optional: main() adds this stage to a fresh install unless PI_AGENT_ANTIGRAVITY=skip, an existing install
# gets it only on request. No shell setup, Google installer, sudo, or login.
stage_antigravity() (
  local asset sha archive got version="" item receipt releases="$PA_CLIS_DIR/antigravity"
  case "$OS:$ARCH" in
    macos:x64) asset=darwin-x64/cli_mac_x64.tar.gz; sha=$PIN_AGY_MACOS_X64_SHA512 ;;
    macos:arm64) asset=darwin-arm/cli_mac_arm64.tar.gz; sha=$PIN_AGY_MACOS_ARM64_SHA512 ;;
    linux:x64|wsl:x64) asset=linux-x64/cli_linux_x64.tar.gz; sha=$PIN_AGY_LINUX_X64_SHA512 ;;
    linux:arm64|wsl:arm64) asset=linux-arm/cli_linux_arm64.tar.gz; sha=$PIN_AGY_LINUX_ARM64_SHA512 ;;
    *) die "unsupported Antigravity platform $OS:$ARCH" ;;
  esac
  [ -x "$PA_NODE_DIR/bin/node" ] || die "run the node stage first"
  mkdir -p "$releases" "$PA_BIN_DIR" "$PA_TMP_DIR"
  # However this ends, what it staged goes: the archive and the unpacked binary are 430 MB. An interruption keeps
  # its own exit status, because main() goes on without Antigravity after a failure but not after Ctrl-C.
  # Not `local`, for the reason given in stage_node.
  stage=""; newdir=""; wrapper=""
  cleanup_agy_stage() {
    local leftover
    for leftover in "$stage" "$newdir" "$wrapper"; do [ -z "$leftover" ] || rm -rf "$leftover"; done
  }
  trap cleanup_agy_stage EXIT
  trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  # A run that was killed outright cleaned nothing up. Older than a day (two with GNU find), so that this never
  # takes the staging of a run that is still at work. Everything temporary here has this one name, which nobody
  # else uses (the wrapper too); -H because tmp may be a link to a larger disk.
  find -H "$PA_TMP_DIR" "$releases" "$PA_BIN_DIR" -maxdepth 1 -name '.pi-agent-agy.*' -mtime +1 -exec rm -rf {} + || true
  # Never replace a command that is not this installer's, and say so before downloading anything. A file equal to
  # the one about to be installed is ours whatever its receipt says: a run interrupted between the two leaves that.
  [ ! -e "$releases/current" ] || [ -L "$releases/current" ] || die "Antigravity current is not a symlink"
  for item in agy pi-agent-agy-session.mjs; do
    [ -e "$PA_BIN_DIR/$item" ] || [ -L "$PA_BIN_DIR/$item" ] || continue
    [ -f "$PA_BIN_DIR/$item" ] && [ ! -L "$PA_BIN_DIR/$item" ] || die "refusing to replace $PA_BIN_DIR/$item"
    if cmp -s "$PA_BIN_DIR/$item" "$HERE/rootfs/bin/$item"; then continue; fi
    receipt="$releases/$item.sha256"
    [ -f "$receipt" ] || die "existing $PA_BIN_DIR/$item is not managed"
    [ "$(cat "$receipt")" = "$(sha256_of "$PA_BIN_DIR/$item")" ] || die "user-modified $PA_BIN_DIR/$item preserved"
  done
  # A release directory is named after its binary's hash; it is intact while the binary still has that hash.
  agy_release_intact() {
    local hash
    [ -f "$releases/$1/agy" ] && [ ! -L "$releases/$1/agy" ] && [ -f "$releases/$1/sha256" ] || return 1
    hash="$(sha256_of "$releases/$1/agy")"
    [ "$(cat "$releases/$1/sha256")" = "$hash" ] || return 1
    case "$1" in "v$PIN_AGY_VERSION-$hash"|"v$PIN_AGY_VERSION-$hash-repair-"*) return 0 ;; *) return 1 ;; esac
  }
  # archive.sha512 says which pinned archive the current release came from. While both hold, only the wrapper is
  # brought up to date and nothing is downloaded.
  if [ -L "$releases/current" ] && [ -f "$releases/archive.sha512" ]; then
    version="$(readlink "$releases/current")"
    if [ "$(cat "$releases/archive.sha512")" != "$sha $version" ] || ! agy_release_intact "$version"; then version=""; fi
  fi
  if [ -n "$version" ]; then
    log "Antigravity $PIN_AGY_VERSION is already here and unchanged"
  else
    stage="$(mktemp -d "$PA_TMP_DIR/.pi-agent-agy.XXXXXXXX")"
    archive="$stage/archive.tgz"
    if [ -n "${PI_AGENT_ASSET_CACHE:-}" ] && [ -f "$PI_AGENT_ASSET_CACHE/${asset##*/}" ]; then
      cp "$PI_AGENT_ASSET_CACHE/${asset##*/}" "$archive" || die "cannot copy the Antigravity archive"
    else
      log "downloading Antigravity $PIN_AGY_VERSION from Google (about 110 MB)"
      # The retries of fetch_verify, and an end to a connection that stalls: nothing else here waits for agy.
      curl -fSL --connect-timeout 30 --speed-limit 1000 --speed-time 60 \
        --retry 10 --retry-all-errors --retry-delay 10 --retry-max-time 300 "$PIN_AGY_BASE/$asset" -o "$archive" \
        || die "Antigravity download failed: $PIN_AGY_BASE/$asset (to install from a copy: put ${asset##*/} in a directory and set PI_AGENT_ASSET_CACHE to it)"
    fi
    if have sha512sum; then got="$(sha512sum "$archive" | awk '{print $1}')"
    elif have shasum; then got="$(shasum -a 512 "$archive" | awk '{print $1}')"
    else die "no SHA-512 tool available"; fi
    [ "$got" = "$sha" ] || die "Antigravity archive SHA-512 mismatch: expected $sha got $got; nothing was changed"
    tar -xzf "$archive" -C "$stage" antigravity || die "Antigravity extraction failed"
    [ -f "$stage/antigravity" ] && [ ! -L "$stage/antigravity" ] || die "invalid Antigravity binary"
    rm -f "$archive"
    chmod 0555 "$stage/antigravity"
    # Stage an immutable version directory, then atomically switch one symlink.
    # A failed download, hash, extraction, or staging step keeps the old target.
    got="$(sha256_of "$stage/antigravity")"
    version="v${PIN_AGY_VERSION}-${got}"
    newdir="$(mktemp -d "$releases/.pi-agent-agy.XXXXXXXX")"
    mv "$stage/antigravity" "$newdir/agy"
    printf '%s\n' "$got" > "$newdir/sha256"
    # Retain a drifted version for inspection and install a fresh verified copy next to it.
    if [ -e "$releases/$version" ] && ! agy_release_intact "$version"; then version="$version-repair-${newdir##*.}"; fi
    if [ ! -e "$releases/$version" ]; then
      # rename(2) itself: where another run was faster, mv would put this directory inside that one. Then that
      # one's is used and this one's goes.
      if PA_NODE -e 'try { require("fs").renameSync(process.argv[1], process.argv[2]) } catch (e) { console.error(e.message); process.exit(1) }' "$newdir" "$releases/$version" 2>"$stage/rename.log"; then newdir=""
      elif ! agy_release_intact "$version"; then die "cannot put Antigravity in place: $(cat "$stage/rename.log")"; fi
    fi
  fi
  # agy replaces its own binary, at launch and on `agy update`, when it can write this directory; the wrapper
  # then refuses the changed file. Without write permission agy leaves it alone. A directory that an earlier
  # installer left writable is closed here too.
  chmod 0555 "$releases/$version" || die "cannot make $releases/$version read-only"
  install -m 0755 "$HERE/rootfs/bin/pi-agent-agy-session.mjs" "$PA_BIN_DIR/pi-agent-agy-session.mjs"
  sha256_of "$PA_BIN_DIR/pi-agent-agy-session.mjs" > "$releases/pi-agent-agy-session.mjs.sha256"
  wrapper="$(mktemp "$PA_BIN_DIR/.pi-agent-agy.XXXXXXXX")"
  install -m 0755 "$HERE/rootfs/bin/agy" "$wrapper"
  # Node rename replaces the symlink itself on both macOS and Linux.
  PA_NODE -e 'const fs=require("fs"),p=require("path"),d=process.argv[1],v=process.argv[2],t=p.join(d,".pi-agent-agy.current-"+process.pid); fs.symlinkSync(v,t); try { fs.renameSync(t,p.join(d,"current")) } finally { try { fs.unlinkSync(t) } catch(e) { if(e.code!=="ENOENT") throw e } }' "$releases" "$version"
  mv "$wrapper" "$PA_BIN_DIR/agy"; wrapper=""
  sha256_of "$PA_BIN_DIR/agy" > "$releases/agy.sha256"
  printf '%s %s\n' "$sha" "$version" > "$releases/archive.sha512"
  [ -f "$PA_SHARED_RUNTIME_DIR/src/antigravity.mjs" ] || warn "shared runtime lacks Antigravity support; install the coordinated shared-runtime candidate for MCP/skills sharing"
  log "Antigravity $PIN_AGY_VERSION installed under $releases. Sign in yourself, in the HOME that will run it: docs/ANTIGRAVITY.md, \"Sign in\""
)

# -------------------------------------------------------------------- paseo ---
stage_paseo() {
  log "stage paseo — managed @getpaseo/cli $PIN_GETPASEO_CLI_VERSION runtime"
  local pl="$PA_PLUGINS_DIR/pi-paseo-plugin"
  [ -d "$pl" ] || die "run 'fetch' first"
  local rt; rt="$(PA_NODE --input-type=module -e "import {prepareRuntimeManifest} from '$pl/src/runtime-layout.mjs'; console.log(prepareRuntimeManifest({runtimeDir:'$PA_PASEO_RUNTIME_DIR'}))")"
  PA_NPM ci --prefix "$rt" --omit=dev --no-audit --no-fund
  if [ "$OS" != macos ]; then
    find "$rt/node_modules/@anthropic-ai" -maxdepth 1 -type d -name '*-musl' -exec rm -rf {} + 2>/dev/null || true
  fi
  PA_NODE --input-type=module -e "import {markRuntimeReady} from '$pl/src/runtime-layout.mjs'; markRuntimeReady({runtimeDir:'$PA_PASEO_RUNTIME_DIR'})"
  log "paseo runtime OK"
}

# ----------------------------------------------------------------- omnigent ---
# Put the pinned uv standalone binary at $PA_BIN_DIR/uv.
#
# It has two consumers. This stage uses it to build the Omnigent venv. And the
# Omnigent plugin looks for `uv` on PATH (pi-agent-env.sh puts $PA_BIN_DIR
# first); when it finds none it bootstraps one itself with
# `python3 -m pip install uv` (src/installer.mjs). Both of those used to depend
# on a working python3, and on a Mac without the Command Line Tools
# /usr/bin/python3 is only an installer stub: `have python3` succeeds, running
# it does not. The binary is the same version the plugin pins, verified against
# a per-triple sha256 in lib/pins.sh, and it fails closed on a mismatch.
ensure_uv() {
  local triple
  case "$OS-$ARCH" in
    macos-arm64)            triple=aarch64-apple-darwin ;;
    macos-x64)              triple=x86_64-apple-darwin ;;
    linux-x64|wsl-x64)      triple=x86_64-unknown-linux-gnu ;;
    linux-arm64|wsl-arm64)  triple=aarch64-unknown-linux-gnu ;;
    *) die "no pinned uv build for $OS-$ARCH" ;;
  esac
  local var="PIN_UV_SHA256_${triple//-/_}"
  local sha="${!var:-}"
  [ -n "$sha" ] || die "lib/pins.sh has no $var"

  if [ -x "$PA_BIN_DIR/uv" ] \
     && [ "$("$PA_BIN_DIR/uv" --version 2>/dev/null | awk '{print $2}')" = "$PIN_UV_VERSION" ]; then
    log "uv $PIN_UV_VERSION already present"; return 0
  fi

  local url="https://github.com/astral-sh/uv/releases/download/${PIN_UV_VERSION}/uv-${triple}.tar.gz"
  local tmp="$PA_TMP_DIR/uv-download"
  rm -rf "$tmp"; mkdir -p "$tmp" "$PA_BIN_DIR"
  fetch_verify "$url" "$sha" "$tmp/uv.tar.gz"
  tar xzf "$tmp/uv.tar.gz" -C "$tmp"
  [ -f "$tmp/uv-$triple/uv" ] || die "uv $PIN_UV_VERSION archive has no uv-$triple/uv (upstream layout changed?)"
  install -m 0755 "$tmp/uv-$triple/uv" "$PA_BIN_DIR/uv"
  rm -rf "$tmp"
  [ "$("$PA_BIN_DIR/uv" --version 2>/dev/null | awk '{print $2}')" = "$PIN_UV_VERSION" ] \
    || die "installed uv does not report version $PIN_UV_VERSION"
  log "uv $PIN_UV_VERSION installed ($triple, sha256 verified)"
}

stage_omnigent() {
  log "stage omnigent — CLI $PIN_OMNIGENT_VERSION in a uv venv"
  ensure_uv
  local reqs="$HERE/vendor/omnigent-requirements.lock"
  [ -f "$reqs" ] || { warn "omnigent requirements.lock not vendored; skipping omnigent (tab still renders, live-connect unavailable)"; return 0; }
  mkdir -p "$PA_OMNIGENT_DIR"
  local uv="$PA_BIN_DIR/uv"
  # Keep uv inside $PI_AGENT_HOME. By default `uv python install` links
  # python3.12 into ~/.local/bin and every uv call caches under ~/.cache/uv --
  # both in the user's real home, and the link dangles once this install is
  # removed. --no-bin and a scoped cache prevent that.
  #
  # The scoped cache is the plugin's own, data/omnigent-plugin/uv-cache, not one of this stage's. The plugin installs
  # the Omnigent it runs (`uv tool install omnigent==<pin>`, constrained by the same lock) when Pi Web starts, and
  # it uses that cache: wheels that this stage has fetched into it are not fetched a second time, and are not kept
  # twice on disk. Until 0.2.19 the stage had a cache of its own, tmp/uv-cache (about 450 MB, never emptied, the
  # same wheels as the plugin's); it is removed below once the stage has worked. Written where PI_AGENT_HOME says,
  # as every other stage: the plugin looks at PI_AGENT_DATA_DIR when that is set, and then does not find them (it
  # downloads as it did before, nothing else changes). The folder is made private as the plugin makes it.
  #
  # uv's own folder locks make this safe next to the plugin using the same cache at the same moment: two uv
  # processes on one cold cache fetched each wheel once, and both installs were complete (docs/OPERATIONS-GOTCHAS.md
  # section 28, "Disk"). Pruning instead would not do: `uv cache prune` removes nothing of a cache whose old
  # releases it still lists, and `--ci` removes every unpacked wheel, which is the same as no cache.
  local uv_cache="$PA_DATA_DIR/omnigent-plugin/uv-cache"
  mkdir -p "$PA_DATA_DIR"
  ( umask 077; mkdir -p "$PA_DATA_DIR/omnigent-plugin" )
  # Linux's default link mode is hardlink: every file of the venv would be a second name of a file of that cache.
  # The plugin installs from it in copy mode on purpose, and refuses files with more than one name in its own
  # environment (docs/OPERATIONS-GOTCHAS.md sections 22 and 27): a venv linked into the cache would give each
  # cache file a second name, and a write through the venv would change what the plugin installs from. copy
  # keeps them apart for the price of a copy of the venv (about 470 MiB, which is in the disk plan). macOS's
  # default, clone, is a copy-on-write copy: what is written to one is not in the other, so that stays.
  local link_mode=copy
  [ "$OS" != macos ] || link_mode=clone
  # Right after it unpacks CPython, uv renames libpython with `install_name_tool`, found through PATH. Without
  # the Command Line Tools that is one more /usr/bin stub: it opens the "install the developer tools?" dialog in
  # the middle of an install that needs no tools, then fails, and uv carries on with a warning. It is the only
  # stub the whole install reaches. The name only matters to something linking against this libpython, which
  # takes the tools too, so a stand-in on PATH for this one call keeps the outcome and loses the dialog.
  local uv_path="$PATH"
  if pa_macos_python3_is_stub; then
    mkdir -p "$PA_TMP_DIR/no-dev-tools"
    printf '#!/bin/sh\nexit 0\n' > "$PA_TMP_DIR/no-dev-tools/install_name_tool"
    chmod 755 "$PA_TMP_DIR/no-dev-tools/install_name_tool"
    uv_path="$PA_TMP_DIR/no-dev-tools:$PATH"
  fi
  PATH="$uv_path" UV_CACHE_DIR="$uv_cache" UV_PYTHON_INSTALL_DIR="$PA_OMNIGENT_DIR/python" \
    "$uv" python install --no-bin "$PIN_PYTHON_VERSION"
  rm -rf "$PA_TMP_DIR/no-dev-tools"
  # --clear: this stage must converge when it is run again over an existing install -- that is how an install
  # is updated ("install the pkg again"). uv 0.12 refuses to create a venv over a non-empty directory
  # ("A virtual environment already exists ... Use the `--clear` flag"), and by then the earlier stages had
  # already replaced the plugin and pi-web trees, leaving the machine half updated. No host runs from this venv
  # (the plugin has its own tool venv under data/omnigent-plugin): it proves that the pinned omnigent can be
  # installed from the hash-locked requirements, and its Python reads the Omnigent config for Agent Connect.
  # `uv pip sync` below rebuilds it.
  UV_CACHE_DIR="$uv_cache" UV_PYTHON_INSTALL_DIR="$PA_OMNIGENT_DIR/python" \
    "$uv" venv --clear --python "$PIN_PYTHON_VERSION" "$PA_OMNIGENT_DIR/venv"
  UV_CACHE_DIR="$uv_cache" UV_LINK_MODE="$link_mode" "$uv" pip sync --python "$PA_OMNIGENT_DIR/venv/bin/python" --require-hashes "$reqs"
  "$PA_OMNIGENT_DIR/venv/bin/python" -c 'import importlib.metadata,sys; assert importlib.metadata.version("omnigent")==sys.argv[1]' "$PIN_OMNIGENT_VERSION"
  # Keep the requirements this venv was just proven against. On every platform the plugin's own
  # `uv tool install omnigent` resolves against them (pi-agent-env.sh points PI_OMNIGENT_UV_CONSTRAINTS
  # here, and the plugin's installer passes it as --constraints): resolved afresh, it picks dependency
  # releases nobody has run together with this Omnigent, and on an Intel Mac some that publish no
  # x86_64 macOS wheel -- see the lock's header. A re-run replaces the file, so an upgrade changes the
  # constraints together with the pinned Omnigent.
  install -m 0644 "$reqs" "$PA_OMNIGENT_DIR/requirements.lock"
  hand_over_omnigent "$PA_OMNIGENT_DIR/venv/bin"
  # The cache of earlier releases of this stage. The venv above is rebuilt from the plugin's cache, so nothing in
  # it is a link into this one any more.
  local legacy="$PA_TMP_DIR/uv-cache"
  if [ -d "$legacy" ] && [ ! -L "$legacy" ]; then
    if rm -rf "$legacy"; then log "removed $legacy, the wheel cache that this stage kept before 0.2.19 (it uses the plugin's now)"
    else warn "could not remove $legacy, the wheel cache that this stage kept before 0.2.19; it is not used any more and can be deleted"; fi
  fi
  log "omnigent OK"
}

# The commands of that venv must not pass for a working Omnigent (docs/OPERATIONS-GOTCHAS.md section 27).
# pi-agent-env.sh puts the venv on PATH, because Agent Connect needs the Python next to an `omnigent` command.
# The Omnigent plugin takes any `omnigent` on PATH that answers `--version`, and then refuses an unpatched one
# that it did not install itself: with the commands that uv writes here, a new installation never got the
# plugin's own copy, and Omnigent could not be set up. So they hand over to that copy, and fail until it exists.
hand_over_omnigent() {
  local name
  for name in omnigent omni; do
    cat > "$1/$name.new" <<'EOF'
#!/bin/sh
# Written by install.sh: runs the Omnigent that the Omnigent plugin has installed for itself.
self="$(readlink -f "$0" 2>/dev/null || echo "$0")"
own="${PI_AGENT_DATA_DIR:-${self%/*}/../../../data}/omnigent-plugin/bin/${self##*/}"
[ -x "$own" ] && exec "$own" "$@"
echo "Omnigent is not installed yet. Pi Web installs it in the background when it starts; without Pi Web, or to try again: pi-omnigent repair" >&2
exit 69
EOF
    chmod 755 "$1/$name.new"
    mv -f "$1/$name.new" "$1/$name"
  done
}

# --------------------------------------------------------------------- wire ---
# The two shared helpers go through the guarded publication of
# lib/shared-helpers.mjs, which keeps whatever was there in .shared-helper-history.
# Without the scoped Node (a wire run before the node stage) nothing can run a
# shared Runtime or these helpers yet, so there is no update to coordinate with:
# install them as earlier kits did, still keeping a different file that was there.
wire_shared_helpers() {
  local f dest keep="" busy
  if [ -x "$PA_NODE_DIR/bin/node" ]; then
    # The guarded update replaces regular files only. Earlier installers
    # replaced a symbolic link at a helper path; keep the link in history.
    # Never while an unfinished update owns the helpers (shared-recover).
    for f in pi-agent-share-state.mjs pi-agent-shared-session.mjs; do
      dest="$PA_BIN_DIR/$f"
      [ -L "$dest" ] || continue
      for busy in "$PI_AGENT_HOME/.shared-runtime-update" "$PI_AGENT_HOME/.shared-runtime-new" "$PI_AGENT_HOME/.shared-runtime-old"; do
        [ ! -e "$busy" ] && [ ! -L "$busy" ] \
          || die "unfinished shared runtime update; run ./install.sh shared-recover, or inspect $busy"
      done
      if [ -z "$keep" ]; then
        mkdir -p "$PI_AGENT_HOME/.shared-helper-history"
        chmod 700 "$PI_AGENT_HOME/.shared-helper-history"
        keep="$(mktemp -d "$PI_AGENT_HOME/.shared-helper-history/link-XXXXXX")"
      fi
      mv "$dest" "$keep/before-$f"
    done
    shared_installer wire-helpers ""
    return
  fi
  for f in pi-agent-share-state.mjs pi-agent-shared-session.mjs; do
    dest="$PA_BIN_DIR/$f"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      ! cmp -s "$HERE/rootfs/bin/$f" "$dest" || continue
      if [ -z "$keep" ]; then
        mkdir -p "$PI_AGENT_HOME/.shared-helper-history"
        chmod 700 "$PI_AGENT_HOME/.shared-helper-history"
        keep="$(mktemp -d "$PI_AGENT_HOME/.shared-helper-history/no-node-XXXXXX")"
      fi
      mv "$dest" "$keep/before-$f"
    fi
    install -m 0644 "$HERE/rootfs/bin/$f" "$dest"
  done
}

# macOS: since 0.2.22 the install keeps its own Claude Code login, and its plaintext fallback is
# $PA_HOME_DIR/.claude/.credentials.json. pi-agent-adopt-logins of a release before 0.2.22 linked that
# path to the user's ~/.claude/.credentials.json, which would hand the install the user's login again.
# The installed script removes only that exact link (--retire-stale-only adopts nothing). Never fatal.
wire_retire_stale_logins() {
  [ "$OS" = macos ] || return 0
  # Only a link can be that leftover: a new or isolated install (no link) never runs the script, which looks up the account.
  [ -L "$PA_HOME_DIR/.claude/.credentials.json" ] || return 0
  [ -x "$PA_BIN_DIR/pi-agent-adopt-logins" ] || return 0
  PI_AGENT_HOME="$PI_AGENT_HOME" "$PA_BIN_DIR/pi-agent-adopt-logins" --retire-stale-only >&2 \
    || warn "pi-agent-adopt-logins --retire-stale-only failed; run $PA_BIN_DIR/pi-agent-adopt-logins --undo once (docs/MACOS.md)"
}

# The Ubuntu tray (0.2.28, docs/DESKTOP-CONTROLS.md "Ubuntu tray"): the panel indicator and its two icons, on Linux only
# (WSL2 has Pi Agent Tray.exe on Windows, macOS has Pi Agent.app). The service stage's `pi-agent desktop install` adds its
# launcher in a desktop session; it needs Ubuntu's python3-gi and AppIndicator packages only when someone starts it, so
# nothing here installs a package or fails the install. Ubuntu Desktop 22.04 and 24.04 lack gir1.2-ayatanaappindicator3-0.1:
# `pi-agent desktop install` then prints the exact apt command (and `pi-agent tray deps`), and the end of the installer
# says it again (tray_packages_reminder).
wire_linux_tray() {
  [ "$OS" = linux ] || return 0
  # Like the scripts of the wire loop, skipped when the source tree lacks it (a partial tree of a test).
  [ -f "$HERE/linux/tray/pi-agent-tray" ] || return 0
  mkdir -p "$PI_AGENT_HOME/share/pi-agent"
  install -m 0755 "$HERE/linux/tray/pi-agent-tray" "$PA_BIN_DIR/pi-agent-tray"
  local f
  for f in pi-agent-tray.png pi-agent-tray-update.png; do
    install -m 0644 "$HERE/linux/tray/$f" "$PI_AGENT_HOME/share/pi-agent/$f"
  done
}

# The last lines of an install on a Linux desktop whose tray launcher is there but whose tray cannot load its libraries:
# the exact apt command of the missing packages, and the command that asks for the password in a window instead.
tray_packages_reminder() {
  local m p names=""
  [ "$OS" = linux ] && [ -x "$PA_BIN_DIR/pi-agent-tray" ] || return 0
  [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/applications/pi-agent-tray.desktop" ] || return 0
  "$PA_BIN_DIR/pi-agent-tray" --check >/dev/null 2>&1 && return 0
  m="$("$PA_BIN_DIR/pi-agent-tray" --missing-packages 2>/dev/null || true)"
  for p in $m; do
    case "$p" in python3-gi|gir1.2-gtk-3.0|gir1.2-ayatanaappindicator3-0.1) names="${names:+$names }$p" ;; esac
  done
  warn "Pi Agent Tray (applications menu) needs Ubuntu packages this desktop lacks. One line in a terminal: sudo apt install ${names:-gir1.2-ayatanaappindicator3-0.1}  -- or: $PA_BIN_DIR/pi-agent tray deps (asks for your password in a window)"
}

stage_wire() {
  log "stage wire — install scripts + symlinks"
  mkdirs
  wire_shared_helpers
  # pi-web-rotate-preview.mjs comes right before pi-web-start.sh on purpose: the start script refuses to start
  # the server without it (docs/OPERATIONS-GOTCHAS.md section 23), so an install that stops half-way must
  # leave the old start script with the new helper, never the new start script without its helper. The Omnigent
  # patches and omnigent-apply-patches.py, the one step that applies them (pi-web-start.sh and the plugin hook
  # both call it), come before them for the same reason. A patch has to be in this list AND in the step's table
  # (docs/OMNIGENT-PATCHES.md); tests/omnigent-apply-patches.sh fails when the two disagree.
  for f in pi-agent-resume.py pi-agent-unshare-omnigent.py pi-agent-env.sh pi claude codex pi-omnigent pi-paseo omnigent-model-options-patch.py omnigent-agy-onboarding-patch.py omnigent-agy-model-switch-patch.py omnigent-agy-rpc-port-patch.py omnigent-agy-instructions-patch.py omnigent-apply-patches.py pi-web-rotate-preview.mjs pi-agent-settings.sh pi-web-start.sh pi-agent pi-agent-adopt-logins pi-agent-session-home pi-agent-session-home-macos pi-agent-host-name pi-agent-host-name.mjs pi-agent-doctor pi-agent-doctor.mjs pi-agent-litellm fix-unicode-space-paths.mjs omnigent-plugin-darwin-patch.mjs omnigent-plugin-session-home-patch.mjs omnigent-plugin-host-name-guard-patch.mjs omnigent-plugin-model-options-hook-patch.mjs; do
    [ -f "$HERE/rootfs/bin/$f" ] && install -m 0755 "$HERE/rootfs/bin/$f" "$PA_BIN_DIR/$f"
  done
  # The loop above skips a file the source tree lacks. This one it must not skip: without it the new start script
  # refuses to start pi-web, so fail here, where the cause is obvious, and not at the first service start.
  [ -x "$PA_BIN_DIR/pi-web-rotate-preview.mjs" ] \
    || die "pi-web-rotate-preview.mjs was not installed (is rootfs/bin/pi-web-rotate-preview.mjs missing from $HERE?); pi-web refuses to start without it -- docs/OPERATIONS-GOTCHAS.md section 23"
  # Settings › AI 帳號 (docs/AI-ACCOUNTS.md): the page server that Pi Web starts inside its own process (the
  # native-ai-accounts Pi Web patch loads lib/pi-ai-accounts/native.mjs at startup), and the page it serves.
  # Read once at Pi Web's start, so replacing them under a running Pi Web takes effect at the next start.
  mkdir -p "$PI_AGENT_HOME/lib/pi-ai-accounts" "$PI_AGENT_HOME/share/pi-ai-accounts"
  for f in store.mjs login.mjs server.mjs disabled.mjs keychain.mjs native.mjs; do
    install -m 0644 "$HERE/rootfs/lib/pi-ai-accounts/$f" "$PI_AGENT_HOME/lib/pi-ai-accounts/$f"
  done
  for f in index.html app.js style.css; do
    install -m 0644 "$HERE/rootfs/share/pi-ai-accounts/$f" "$PI_AGENT_HOME/share/pi-ai-accounts/$f"
  done
  # The release this install is (pi-agent update-check compares it with the newest release) and the icon of the
  # applications-menu entry (pi-agent desktop install; docs/DESKTOP-CONTROLS.md).
  if [ -f "$HERE/VERSION" ]; then install -m 0644 "$HERE/VERSION" "$PI_AGENT_HOME/VERSION"; fi
  mkdir -p "$PI_AGENT_HOME/share/pi-agent"
  install -m 0644 "$HERE/rootfs/share/pi-agent/pi-agent.svg" "$PI_AGENT_HOME/share/pi-agent/pi-agent.svg"
  wire_linux_tray
  # Host name: the plugin patch (also applied by `fetch`; a no-op when already
  # there, which is what makes this cover an install fetched before it existed)
  # and a unique default name when the install has none. An existing name is
  # never replaced -- one that equals the machine's own gets a warning instead.
  apply_host_name_guard
  apply_model_options_hook
  seed_host_name
  # macOS only: a flock(1) for the Omnigent plugin's locked(). macOS ships none,
  # and the darwin patch makes the plugin look on PATH, where pi-agent-env.sh puts
  # $PA_BIN_DIR first -- so this shim is what it finds, with or without Homebrew.
  # Never on Linux: util-linux's flock is the real thing there, and a shim first
  # on PATH would shadow it for every agent shell too.
  if [ "$OS" = macos ]; then
    wire_retire_stale_logins
    install -m 0755 "$HERE/rootfs/bin/flock" "$PA_BIN_DIR/flock"
    # What bin/claude puts ahead of the /usr/bin/git stub on a Mac without the Command Line Tools.
    mkdir -p "$PA_BIN_DIR/no-dev-tools"
    install -m 0755 "$HERE/rootfs/bin/no-dev-tools/git" "$PA_BIN_DIR/no-dev-tools/git"
    # The tmux the pkg bundles (scripts/build-macos-tmux.sh): Omnigent's native
    # Pi harness runs the Pi TUI inside it, and Omnigent finds it with
    # shutil.which("tmux") -- PATH order, where $PA_BIN_DIR comes first. A git
    # clone has no tools/ and keeps the Homebrew fallback in preflight.
    if [ -x "$HERE/tools/bin/tmux" ]; then
      install -m 0755 "$HERE/tools/bin/tmux" "$PA_BIN_DIR/tmux"
      if [ -d "$HERE/tools/licenses" ]; then
        mkdir -p "$PI_AGENT_HOME/share/licenses"
        cp -p "$HERE/tools/licenses/"* "$PI_AGENT_HOME/share/licenses/"
      fi
      log "installed bundled tmux ($("$PA_BIN_DIR/tmux" -V 2>/dev/null || echo '?'))"
    fi
    # python3 for the Omnigent plugin's dependency discovery, only on a Mac
    # whose /usr/bin/python3 is the Command Line Tools stub. Discovery resolves
    # `python3` by walking PATH and runs `python3 --version` on every refresh,
    # and a failed probe is not cached -- so on such a Mac every refresh hits
    # the stub and opens the "install developer tools?" dialog. $PA_BIN_DIR is
    # first on pi-web's PATH (after the plugin's own state dirs, which hold no
    # python3), so a link here is what discovery finds. It points at the
    # uv-managed CPython the omnigent stage installed -- the base interpreter,
    # not the omnigent venv. A Mac with a real python3 keeps it: a python3 here
    # would shadow it for every agent shell too, so an earlier link is removed.
    local py_link="$PA_BIN_DIR/python3" py_base="" py_cand
    if pa_macos_python3_is_stub; then
      for py_cand in "$PA_OMNIGENT_DIR/python/cpython-$PIN_PYTHON_VERSION-"*/bin/"python${PIN_PYTHON_VERSION%.*}"; do
        [ -x "$py_cand" ] && { py_base="$py_cand"; break; }
      done
      if [ -e "$py_link" ] && [ ! -L "$py_link" ]; then
        warn "$py_link exists and is not a link -- leaving it; it is what Omnigent's discovery will run"
      elif [ -n "$py_base" ] && [ "$("$py_base" --version 2>&1)" = "Python $PIN_PYTHON_VERSION" ]; then
        ln -sfn "$py_base" "$py_link"
        log "linked python3 to the uv-managed CPython $PIN_PYTHON_VERSION (/usr/bin/python3 is only the Command Line Tools stub)"
      else
        warn "/usr/bin/python3 is the Command Line Tools stub and the uv-managed CPython is missing (run the omnigent stage); Omnigent's dependency check may open the developer-tools dialog"
      fi
    elif [ -L "$py_link" ]; then
      case "$(readlink "$py_link")" in
        "$PA_OMNIGENT_DIR"/python/*) rm -f "$py_link"; log "removed the python3 link: this Mac has a real python3 now" ;;
      esac
    fi
  fi
  # register the Omnigent + Paseo plugins as pi extensions so their settings
  # tabs are enabled out of the box (seed once; never clobber a user's choice)
  if [ -d "$PA_PLUGINS_DIR/pi-omnigent-plugin" ] && [ ! -f "$PA_DATA_DIR/settings.json" ]; then
    mkdir -p "$PA_DATA_DIR"
    printf '{\n  "packages": [\n    "%s",\n    "%s"\n  ]\n}\n' \
      "$PA_PLUGINS_DIR/pi-omnigent-plugin" "$PA_PLUGINS_DIR/pi-paseo-plugin" > "$PA_DATA_DIR/settings.json"
    log "registered Omnigent + Paseo plugins in settings.json"
  fi
  # plugins require pi-web's node_modules (match the image symlink)
  local pw="$PA_PIWEB_DIR/lib/node_modules/@agegr/pi-web/node_modules"
  if [ -d "$pw" ]; then
    for p in pi-omnigent-plugin pi-paseo-plugin; do
      [ -d "$PA_PLUGINS_DIR/$p" ] && ln -sfn "$pw" "$PA_PLUGINS_DIR/$p/node_modules"
    done
    # Wrappers, not symlinks: a symlink to cli.mjs runs with the caller's HOME,
    # and the plugin resolves its Omnigent config from $HOME/.omnigent -- so
    # `pi-omnigent connect` typed in an ordinary shell would write the machine
    # owner's live Omnigent host rather than this install's. The wrappers source
    # pi-agent-env.sh first. Installed from rootfs/ by the loop above; drop any
    # symlink an older install left behind.
    for legacy in pi-omnigent pi-paseo; do
      [ -L "$PA_BIN_DIR/$legacy" ] && rm -f "$PA_BIN_DIR/$legacy"
    done
  fi
  # A real pi-web on PATH so the Omnigent host launcher (install-host, run from
  # pi-web-start.sh) can find it as realWeb — this is what lets a connected
  # engine actually get models + pass verification. Mirrors the container's
  # /usr/local/bin/pi-web.
  if [ -d "$PA_PIWEB_DIR" ]; then
    # Pi Web 0.25.0 has `pi-web update`, which installs the newest @agegr/pi-web from npm. This tree is not that
    # package: it is built from a pinned commit with the Omnigent, Agent Connect and AI 帳號 patches, and bound to this
    # release. Upstream's update refuses a tree that is not a global npm install but then tells the user to run
    # `npm install -g @agegr/pi-web@latest`, which would put an unpatched Pi Web next to this one. The wrapper refuses
    # `update` itself and names the kit's way (README, "Install"). Every other command and a bare
    # start (the Omnigent launcher's realWeb) go to Pi Web unchanged.
    cat > "$PA_BIN_DIR/pi-web" <<'WRAP'
#!/bin/bash
SELF="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
: "${PI_AGENT_HOME:=$(dirname "$SELF")}"
if [ "${1:-}" = update ]; then
  echo "pi-web update is turned off in Pi Agent: this Pi Web is built and pinned by the Pi Agent installer (with the Omnigent, Agent Connect and AI accounts patches), and npm's @agegr/pi-web would replace none of it. To update Pi Agent, run ./install.sh from the checkout of a newer Pi Agent release with its own Pi Web artifact (README, \"Install\")." >&2
  exit 1
fi
exec "$PI_AGENT_HOME/node/bin/node" "$PI_AGENT_HOME/piweb/lib/node_modules/@agegr/pi-web/bin/pi-web.js" "$@"
WRAP
    chmod +x "$PA_BIN_DIR/pi-web"
  fi
  # macOS: the Security framework resolves the login Keychain from
  # $HOME/Library/Keychains, and pi-agent-env.sh scopes HOME -- so every keychain
  # call made by this install returns errSecNoDefaultKeychain (-25307). Claude
  # Code keeps its credentials there, so the scoped install reports
  # "Not logged in" even when the user IS logged in, and `claude auth login`
  # then fails with "Couldn't save your login. If your Mac's keychain is
  # locked, unlock it and log in again." That message is misleading: the
  # keychain is not locked, it cannot be found. Link the real one in.
  #
  # Only this one directory is shared, and it is the user's own keychain on
  # their own machine -- the rest of the scoping (data, sessions, .omnigent
  # host identity, shared skills/MCP) is untouched.
  if [ "$OS" = macos ] && [ "${PI_AGENT_LINK_KEYCHAIN:-1}" != 0 ]; then
    local real_home; real_home="$(eval echo "~$(id -un)")"
    if [ -n "$real_home" ] && [ -d "$real_home/Library/Keychains" ] && [ "$real_home" != "$PI_AGENT_HOME" ]; then
      mkdir -p "$PA_HOME_DIR/Library"
      if [ -e "$PA_HOME_DIR/Library/Keychains" ] && [ ! -L "$PA_HOME_DIR/Library/Keychains" ]; then
        warn "$PA_HOME_DIR/Library/Keychains exists and is not a symlink — leaving it; Claude Code will report 'Not logged in'"
      else
        ln -sfn "$real_home/Library/Keychains" "$PA_HOME_DIR/Library/Keychains"
        log "linked the login Keychain into the scoped home (Claude Code reads its credentials from there)"
      fi
    fi
  fi
  log "wire OK — bin at $PA_BIN_DIR"
}

# ------------------------------------------------------------------ service ---
# The PI_WEB_PORT of this install's existing unit or plist (never another install's), or nothing.
service_unit_port() {
  local f p=""
  case "$OS" in
    linux|wsl) f="$(pa_set_systemd_user_dir)/pi-web.service"
      if [ -f "$f" ] && grep -qxF "Environment=$(pa_unit_env PI_AGENT_HOME "$PI_AGENT_HOME")" "$f"; then
        p="$(sed -n 's/^Environment=PI_WEB_PORT=//p' "$f" | head -n 1)"
      fi ;;
    macos) f="$HOME/Library/LaunchAgents/${PI_AGENT_LAUNCHD_LABEL:-io.woowtech.pi-agent}.plist"
      if [ -f "$f" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :EnvironmentVariables:PI_AGENT_HOME' "$f" 2>/dev/null)" = "$PI_AGENT_HOME" ]; then
        p="$(/usr/libexec/PlistBuddy -c 'Print :EnvironmentVariables:PI_WEB_PORT' "$f" 2>/dev/null || true)"
      fi ;;
  esac
  if pa_set_port_check "$p"; then printf '%s\n' "$p"; fi
}

# The port of the service, kept across reinstalls and upgrades (docs/DESKTOP-CONTROLS.md). The kept port is the one saved
# by `pi-agent port` or an earlier install, else the PI_WEB_PORT of this install's existing unit or plist (an install from
# before 0.2.26, which kept it only there), else 30141. PI_WEB_PORT from the environment replaces it only when it differs
# from the port of this install's unit or plist (none yet counts as different) AND the installer does not run inside Pi
# Agent: Pi Web's own terminal and conversations inherit the PI_WEB_PORT Pi Web was started with, which after a
# `pi-agent port N` there is the old port, so taking it would undo that change without a word; there the kept port stays
# and a WARN says so (pi-agent port N changes it). Always saved, so every reader -- pi-web-start.sh, pi-agent open/url,
# pi-agent-session-home -- finds the same value.
service_port() {
  local p="" unit_p kept
  unit_p="$(service_unit_port)"
  if kept="$(pa_set_saved_port)"; then :
  else
    if [ -e "$(pa_set_port_file)" ]; then warn "$(pa_set_port_file) holds no port Pi Web can use; it is replaced"; fi
    kept="${unit_p:-$PA_SET_DEFAULT_PORT}"
  fi
  p="$kept"
  if [ -n "${PI_WEB_PORT:-}" ] && [ "$PI_WEB_PORT" != "$kept" ]; then
    if [ -n "${PI_CODING_AGENT_DIR:-}" ]; then
      warn "PI_WEB_PORT=$PI_WEB_PORT is not used: this installer runs inside Pi Agent (PI_CODING_AGENT_DIR is set), whose terminals inherit the port Pi Web was started with; the saved port $kept stays. To change it: pi-agent port <N>"
    elif [ -n "$unit_p" ] && [ "$PI_WEB_PORT" = "$unit_p" ]; then
      log "PI_WEB_PORT=$PI_WEB_PORT is the port already in this install's service file; the saved port $kept stays (pi-agent port <N> changes it)"
    else
      p="$PI_WEB_PORT"
    fi
  fi
  pa_set_port_check "$p" || die "$(pa_set_port_problem "$p") (PI_WEB_PORT)"
  pa_set_save_port "$p" || die "could not save the port in $(pa_set_port_file)"
  printf '%s\n' "$p"
}

# The applications-menu entry on a Linux desktop (docs/DESKTOP-CONTROLS.md), and since 0.2.28 the launcher of the Ubuntu
# tray next to it: only when this runs in a desktop session, or when PI_AGENT_DESKTOP=install asks for it;
# PI_AGENT_DESKTOP=skip never. `pi-agent desktop install|remove` does the same by hand. The tray's start at login is
# never turned on here: that is the user's switch in its menu (pi-agent tray login on). Never on WSL2 (Windows opens the page) or macOS (Pi Agent.command), and never a failed install.
service_desktop_entry() {
  local want="${PI_AGENT_DESKTOP:-auto}"
  case "$want" in auto|install|skip) ;; *) warn "PI_AGENT_DESKTOP must be auto, install or skip, not '$want'; no applications-menu entry"; return 0 ;; esac
  [ "$OS" = linux ] && [ "$want" != skip ] || return 0
  if [ "$want" = auto ] && [ -z "${XDG_CURRENT_DESKTOP:-}${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
    log "no desktop session here: no applications-menu entry (pi-agent desktop install adds it later)"
    return 0
  fi
  "$PA_BIN_DIR/pi-agent" desktop install 2>&1 | relay_helper_output || warn "the applications-menu entry was not written (pi-agent desktop install)"
}

stage_service() {
  log "stage service"
  PIN_PI_WEB_PORT="$(service_port)"
  case "$OS" in
    linux|wsl)
      if have systemctl && systemctl --user show-environment >/dev/null 2>&1; then
        # The unit below runs pi-web-start.sh with --omnigent-patches and --no-omnigent-patches. A start script of an
        # older kit ignores both: it would run all of Pi Web as ExecStartPre=, which systemd stops after TimeoutStartSec=
        # and starts again, without end. The stage wire puts this kit's script in place; `./install.sh service` on its
        # own, from a newer kit over an older install, is refused here, before anything is written.
        if [ -f "$PA_BIN_DIR/pi-web-start.sh" ] && ! grep -q -e '--no-omnigent-patches)' "$PA_BIN_DIR/pi-web-start.sh"; then
          die "$PA_BIN_DIR/pi-web-start.sh is the start script of an older kit (it has no --omnigent-patches), which the service of this installer needs: run ./install.sh wire service"
        fi
        # The folder systemd --user reads (pi-agent-settings.sh, pa_set_systemd_user_dir: the manager's own
        # XDG_CONFIG_HOME, else ~/.config); `pi-agent port` edits the unit in the same place.
        local unitdir; unitdir="$(pa_set_systemd_user_dir)"; mkdir -p "$unitdir"
        # Autostart (pi-agent autostart): turned on by the first install; a reinstall or an upgrade keeps a choice of off
        # (the unit was there and is disabled), and then only starts Pi Web now, without enabling it.
        local had_unit="" autostart_off=""
        if [ -f "$unitdir/pi-web.service" ]; then had_unit=1; fi
        # ExecStartPre= runs the step that patches Omnigent, and ExecStart= the rest of the start without it
        # (pi-web-start.sh, "--omnigent-patches" and "--no-omnigent-patches"): systemd counts a Type=simple service as
        # started as soon as its ExecStart= is forked, and woow-native-connection.service, which starts the host, is
        # ordered after this one, so with the step inside ExecStart= the host could load Omnigent while the step was still
        # to come or writing. The "-" keeps a failure of the step from stopping Pi Web (the step never fails the start
        # either), and TimeoutStartSec= leaves room for the step's own 90 s.
        cat > "$unitdir/pi-web.service" <<EOF
[Unit]
Description=Woow Pi Agent (pi-web)
After=network-online.target

[Service]
Type=simple
Environment=$(pa_unit_env PI_AGENT_HOME "$PI_AGENT_HOME")
Environment=PI_WEB_PORT=$PIN_PI_WEB_PORT
TimeoutStartSec=180
ExecStartPre=-$(pa_unit_exec "$PA_BIN_DIR/pi-web-start.sh") --omnigent-patches
ExecStart=$(pa_unit_exec "$PA_BIN_DIR/pi-web-start.sh") --no-omnigent-patches
Restart=on-failure
RestartSec=3
RestartPreventExitStatus=$PA_SET_PORT_BUSY_EXIT

[Install]
WantedBy=default.target
EOF
        cat > "$unitdir/woow-native-connection.service" <<EOF
[Unit]
Description=Resume the authorized Pi Omnigent host
Wants=pi-web.service
After=pi-web.service omnigent-server.service
PartOf=pi-web.service

[Service]
Type=oneshot
RemainAfterExit=yes
Environment=$(pa_unit_env PI_AGENT_HOME "$PI_AGENT_HOME")
ExecStart=/usr/bin/python3 $(pa_unit_exec "$PA_BIN_DIR/pi-agent-resume.py")
TimeoutStartSec=900
Restart=on-failure
RestartSec=30

[Install]
WantedBy=pi-web.service
EOF
        local running=""
        if systemctl --user is-active --quiet pi-web.service; then running=1; fi
        if [ -z "$running" ] && pa_set_port_in_use "$PIN_PI_WEB_PORT"; then
          warn "port $PIN_PI_WEB_PORT is already used by another program (for example the Pi Web desktop app, which also uses 30141): Pi Web will not start until it is free. Give Pi Agent another port with: $PA_BIN_DIR/pi-agent port <N> --restart"
        fi
        systemctl --user daemon-reload
        if [ -n "$had_unit" ] && [ "$(systemctl --user is-enabled pi-web.service 2>/dev/null || true)" = disabled ]; then autostart_off=1; fi
        systemctl --user enable woow-native-connection.service
        if [ -n "$autostart_off" ]; then
          systemctl --user start pi-web.service
          log "autostart stays off, as it was chosen (pi-agent autostart off): pi-web.service is not enabled; pi-agent autostart on turns it on"
        else
          systemctl --user enable --now pi-web.service
        fi
        systemctl --user start --no-block woow-native-connection.service
        command -v loginctl >/dev/null 2>&1 && loginctl enable-linger "$USER" >/dev/null 2>&1 || true
        if [ -z "$running" ]; then
          if [ -n "$autostart_off" ]; then log "systemd --user service started (not enabled: autostart is off)"
          else log "systemd --user service enabled + started"; fi
        else
          # Not from here: the installer may have been started from a conversation that runs inside pi-web.
          warn "pi-web was running already and still runs the version from before. Restart it from a terminal on this machine, not from a conversation in Pi Web or Omnigent, which the restart ends: systemctl --user restart pi-web.service"
        fi
      else
        warn "no systemd --user; start manually with: PI_AGENT_HOME=$PI_AGENT_HOME $PA_BIN_DIR/pi-agent start"
      fi ;;
    macos)
      local label="${PI_AGENT_LAUNCHD_LABEL:-io.woowtech.pi-agent}"
      case "$label" in ""|*[!a-zA-Z0-9._-]*) die "invalid PI_AGENT_LAUNCHD_LABEL" ;; esac
      local plist="$HOME/Library/LaunchAgents/$label.plist"; mkdir -p "$(dirname "$plist")"
      cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$PA_BIN_DIR/pi-web-start.sh</string></array>
  <key>EnvironmentVariables</key><dict><key>PI_AGENT_HOME</key><string>$PI_AGENT_HOME</string><key>PI_WEB_PORT</key><string>$PIN_PI_WEB_PORT</string></dict>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$PA_LOG_DIR/pi-web.log</string>
  <key>StandardErrorPath</key><string>$PA_LOG_DIR/pi-web.log</string>
</dict></plist>
EOF
      if [ "${PI_AGENT_LAUNCHD_EPHEMERAL:-0}" = 1 ]; then
        # Owned temporary jobs: no launchd persistent enable/disable database.
        # A missing GUI domain is an error, never a successful manual fallback.
        launchctl bootstrap "gui/$(id -u)" "$plist"
      else
        launchctl unload "$plist" 2>/dev/null || true
        launchctl load -w "$plist"
      fi
      log "launchd agent loaded" ;;
  esac
  service_desktop_entry
  log "pi-web will serve http://127.0.0.1:$PIN_PI_WEB_PORT (port saved in $(pa_set_port_file); pi-agent port <N> changes it)"
}

# The macOS launcher creates these bookkeeping files before it invokes us.
# Any other existing entry means an existing/partial install: keep its choice.
pa_antigravity_fresh() (
  [ -e "$PI_AGENT_HOME" ] || return 0
  [ -d "$PI_AGENT_HOME" ] || return 1
  shopt -s nullglob dotglob
  local item
  for item in "$PI_AGENT_HOME"/*; do
    case "${item##*/}" in logs|.macos-setup.lock|.macos-pkg-incomplete) ;; *) return 1 ;; esac
  done
  return 0
)

# What the Omnigent plugin says about the Omnigent it manages, at the very end of an install, when it is not the release
# that this one pins (docs/OPERATIONS-GOTCHAS.md section 28). It replaces its Omnigent itself, the next time Pi Web
# starts, and defers that when the disk is short or a process still runs from the old one, and then it is only a
# line in `pi-omnigent status` and a warning in `pi-agent doctor`: nobody reads those after an install that said
# "done". So the install says it, with the reason the plugin recorded (its own sentence, cleaned of anything a
# terminal would act on) and the command that does it by hand. Best effort: it never fails an install, and it says
# nothing when there is nothing to say, no plugin yet, or no answer within 45 seconds.
report_omnigent_upgrade() {
  local bin="$PA_BIN_DIR/pi-omnigent" out line
  [ -x "$bin" ] && [ -x "$PA_NODE_DIR/bin/node" ] || return 0
  out="$(PA_NODE -e '
    const { spawnSync } = require("node:child_process");
    const bin = process.argv[1];
    const run = spawnSync(bin, ["status"], { encoding: "utf8", timeout: 45000, maxBuffer: 16 * 1024 * 1024 });
    let status; try { status = JSON.parse(run.stdout); } catch { process.exit(0); }
    const up = status && status.upgrade;
    if (!up || up.code !== "OMNIGENT_UPGRADE_PENDING") process.exit(0);
    const plain = (text, max) => String(text).replace(/[\u0000-\u001f\u007f-\u009f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, max);
    const release = text => typeof text === "string" && /^[0-9A-Za-z.+-]{1,40}$/.test(text) ? text : "?";
    // What the plugin recorded about why it has not replaced Omnigent. Either a reason of its own (upgrade.reason, or a damaged
    // copy), which it writes in three languages (hints; `message` is Traditional Chinese, and the English one is for this log),
    // or an issue that it stored, whose English sentences are its details (the message is Chinese) or, for a plugin that stores
    // only a message, the message. The issue with derived: true is the generic notice of the plugin, made when it has stored nothing:
    // that is "has not tried yet", not a reason.
    const english = node => node.hints && typeof node.hints.en === "string" ? node.hints.en : typeof node.message === "string" ? node.message : "";
    const said = issue => Array.isArray(issue.details) && issue.details.length && issue.details.every(item => typeof item === "string")
      ? issue.details.join(" ") : typeof issue.message === "string" ? issue.message : "";
    const stored = status.issue && status.issue.code === "OMNIGENT_UPGRADE_PENDING" && status.issue.derived !== true ? status.issue : null;
    const reasoned = (typeof up.reason === "string" && up.reason) || up.damage;
    const why = plain(reasoned ? english(up) : stored ? said(stored) : "", 400);
    // `pi-omnigent repair --update` stops the plugin host and replaces; after a replacement that could not be undone or
    // that is still running, the plugin names `pi-omnigent repair`, which puts the old copy back or finishes the check.
    const verb = up.command === "pi-omnigent repair" ? "repair" : "repair --update";
    console.log(up.damage && String(up.from) === String(up.to)
      ? "The Omnigent installed here (" + release(up.to) + ") is damaged, and the plugin has not reinstalled it (OMNIGENT_UPGRADE_PENDING)."
      : "Omnigent " + release(up.from) + " is still installed here, and this release expects " + release(up.to) + " (OMNIGENT_UPGRADE_PENDING).");
    console.log(why ? "The plugin said why it has not replaced it: " + why
      : "The plugin has not tried yet. It replaces Omnigent the next time Pi Web starts (conversations that are running then end), and says why in this status when it cannot.");
    console.log("To do it by hand, when running conversations may end: " + bin + " " + verb);
  ' "$bin" 2>/dev/null)" || return 0
  [ -n "$out" ] || return 0
  while IFS= read -r line; do warn "$line"; done <<< "$out"
  # On a Mac the host outlives Pi Web, and the plugin of this release stops a host only when it can prove from the receipt that the
  # process is its own (a start time). The host that is running now was started by the plugin of 0.2.18, which wrote no start time on a
  # Mac (it read it from /proc, which a Mac does not have), so the command above refuses and changes nothing: the plugin turns the
  # adapter's HOST_PROCESS_MISMATCH into OMNIGENT_UPGRADE_PENDING with the reason quit-by-hand, which says to quit the host by hand
  # once, and the host is stopped by hand first (docs/OPERATIONS-GOTCHAS.md section 28, "The one restart", Mac; read against plugin
  # bf82010, not run on a Mac).
  if [ "$(pa_os)" = macos ]; then
    warn "On a Mac a host that the plugin of 0.2.18 started cannot be proven to be the plugin's own (its receipt has no start time, because a Mac has no /proc), so the command above refuses to stop it (it answers OMNIGENT_UPGRADE_PENDING with the reason quit-by-hand) and changes nothing: stop the host by hand first, with HOME=\"$PA_HOME_DIR\" OMNIGENT_CONFIG_HOME=\"$PA_HOME_DIR/.omnigent\" \"${PI_AGENT_DATA_DIR:-$PA_DATA_DIR}/omnigent-plugin/uv/tools/omnigent/bin/omnigent\" host stop, and then run the command above (docs/OPERATIONS-GOTCHAS.md section 28, \"The one restart\", Mac)."
  fi
  return 0
}

ALL_STAGES=(preflight node fetch piweb clis shared paseo omnigent wire service)
run_stage() { "stage_$1"; }

main() {
  local stages=("$@") setting="${PI_AGENT_ANTIGRAVITY:-auto}" pending="$PI_AGENT_HOME/.antigravity-default-pending" existing="" optional="" mark="" unmark="" missing="" s rc
  case "${1:-}" in
    shared-release)
      [ "$#" -eq 2 ] || die "usage: install.sh shared-release VERSION"
      shared_release "$2"
      return ;;
    shared-rollback)
      [ "$#" -eq 1 ] || die "usage: install.sh shared-rollback"
      shared_installer rollback ""
      return ;;
    shared-recover)
      [ "$#" -eq 1 ] || die "usage: install.sh shared-recover"
      shared_installer recover ""
      return ;;
    shared-prune)
      { [ "$#" -eq 1 ] || { [ "$#" -eq 2 ] && [ "$2" = --dry-run ]; }; } || die "usage: install.sh shared-prune [--dry-run]"
      shared_installer prune "${2:-}"
      return ;;
  esac
  for s in "$@"; do
    case "$s" in shared-release|shared-rollback|shared-recover|shared-prune) die "shared maintenance must run alone" ;; esac
  done
  case "$setting" in auto|install|skip) ;; *) die "PI_AGENT_ANTIGRAVITY must be auto, install, or skip" ;; esac
  if [ "${#stages[@]}" -eq 0 ]; then
    stages=(preflight node fetch piweb clis shared paseo omnigent wire)
    case "$setting" in
      install) stages+=(antigravity) ;;
      auto)
        # Only a new installation opts in automatically. An existing user's agy
        # retains priority; an existing Pi installation keeps its former choice.
        existing="$(command -v agy 2>/dev/null || true)"
        if { pa_antigravity_fresh || [ -f "$pending" ]; } && [ -z "$existing" ] && [ ! -e "$HOME/.local/bin/agy" ]; then
          stages+=(antigravity); optional=antigravity; mark=1
        elif [ -L "$PA_CLIS_DIR/antigravity/current" ]; then
          log "the managed Antigravity is left as it is; ./install.sh antigravity updates it"
        else
          log "Antigravity auto-install skipped (existing install or user agy); use PI_AGENT_ANTIGRAVITY=install to opt in"
        fi ;;
      skip) unmark=1; log "Antigravity skipped by request" ;;
    esac
    stages+=(service)
  fi
  # Before anything is written or removed, the Antigravity marker included: a refusal leaves the machine as it was. A blank in the
  # install location is looked at first, for the list that is about to run: only the stage omnigent is refused for it, and its
  # cause is said now, not left to the plugin to fail on at its first start (lib/common.sh pa_check_install_root).
  pa_check_install_root "$optional" "${stages[@]}"
  pa_check_disk "${stages[@]}"
  # A PI_WEB_PORT that the service stage would refuse is said now, before the long stages.
  if [ -n "${PI_WEB_PORT:-}" ] && ! pa_set_port_check "$PI_WEB_PORT"; then die "$(pa_set_port_problem "$PI_WEB_PORT") (PI_WEB_PORT). Nothing was changed."; fi
  if [ -n "$mark" ]; then mkdir -p "$PI_AGENT_HOME"; : > "$pending"; fi
  if [ -n "$unmark" ] && [ -f "$pending" ]; then rm -f "$pending"; fi
  for s in "${stages[@]}"; do
    case " ${ALL_STAGES[*]} antigravity " in *" $s "*) ;; *) die "unknown stage: $s" ;; esac
    if [ "$s" != "$optional" ]; then
      run_stage "$s"
    else
      # Nobody asked for this one, and nothing else needs it: Google being out of reach must not cost the rest of
      # the installation. Not written as `( ... ) || warn`: that turns errexit off inside, and the stage would go
      # on after a failed step.
      set +e; ( set -e; run_stage "$s" ); rc=$?; set -e
      case "$rc" in
        0) ;;
        129|130|143) exit "$rc" ;;
        *) missing=1
           warn "Antigravity was not installed. Nothing else in Pi Agent needs it, so the installation goes on. The next ./install.sh tries again, ./install.sh antigravity does it now, and PI_AGENT_ANTIGRAVITY=skip ./install.sh stops the tries." ;;
      esac
    fi
    if [ "$s" = antigravity ] && [ -z "$missing" ]; then rm -f "$pending"; fi
  done
  log "done: ${stages[*]}${missing:+ (without Antigravity)}"
  case " ${stages[*]} " in *" service "*) tray_packages_reminder || true ;; esac
  case " ${stages[*]} " in *" fetch "*|*" wire "*|*" service "*) report_omnigent_upgrade || true ;; esac
}
if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
