#!/usr/bin/env bash
# Sourced by the suites that unpack the pinned omnigent plugin and apply the install-time plugin patches to it
# (model-options-hook.sh, resume-no-proc.sh, intel-mac.sh). It runs tests/plugin-patch-coverage.mjs and reports the
# result through the suite's own ok()/no(): one PASS when every check held, and one FAIL per check that did not.
# So a plugin version that is missing from one of the four patch scripts' lists is a FAIL named after the script --
# not a patch that prints SKIPPING while the rest of the suite goes on (and partly passes). The suite must define
# ok() and no() before it calls this.
#
#   plugin_patch_coverage <node> <kit root> <the pinned plugin archive the suite unpacked> <scratch dir>
plugin_patch_coverage() {
  local node="$1" root="$2" tgz="$3" out="$4/plugin-patch-coverage.out" line tab=$'\t' good=0 bad=0
  "$node" "$root/tests/plugin-patch-coverage.mjs" --root "$root" --pinned-only --tgz "$tgz" > "$out" 2>&1
  while IFS= read -r line; do
    case "$line" in
      ok\ *) good=$((good + 1)) ;;
      no\ *) bad=$((bad + 1)); line="${line#no }"; no "${line%%"$tab"*}" "${line#*"$tab"}" ;;
    esac
  done < "$out"
  # A checker that crashed before its last line would otherwise leave nothing to fail on.
  if ! grep -q '^SUMMARY ' "$out"; then no "the plugin patch coverage check ran to the end" "$(tail -3 "$out" | tr '\n' ' ')"
  elif [ "$bad" = 0 ]; then ok "the four plugin patches cover the pinned plugin, apply to it cleanly and are idempotent ($good checks, tests/plugin-patch-coverage.mjs)"
  fi
}
