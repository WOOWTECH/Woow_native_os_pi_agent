#!/bin/bash
# Build Pi Agent.app, the menu bar control of a Pi Agent install (macos/tray, docs/MACOS-MENU-BAR-APP.md).
#
#   scripts/build-macos-tray.sh --arch arm64|x64 --out DIR [--version V]
#
# Needs macOS with swiftc (Xcode or the Command Line Tools). Writes DIR/Pi Agent.app with an ad-hoc signature,
# which Apple silicon needs to run any binary and which seals the bundle's resources. Distribution signing
# (Developer ID, hardened runtime, timestamp) is build-macos-pkg.sh's --sign-app, which signs this app together
# with the bundled tmux. Bash 3.2 compatible (macOS /bin/bash).
set -euo pipefail
umask 022

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
die() { printf '[build-macos-tray] ERROR: %s\n' "$*" >&2; exit 1; }
say() { printf '[build-macos-tray] %s\n' "$*"; }

ARCH="" OUT="" VERSION="${PI_AGENT_VERSION:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --arch)    ARCH="${2:-}"; shift 2 ;;
    --out)     OUT="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done
case "$ARCH" in arm64) TARGET=arm64 ;; x64) TARGET=x86_64 ;; *) die '--arch must be arm64 or x64' ;; esac
[ -n "$OUT" ] || die '--out DIR is required'
[ "$(uname -s)" = Darwin ] || die 'macOS is required (swiftc with the macOS SDK)'
command -v swiftc >/dev/null 2>&1 || die 'no swiftc: install the Xcode Command Line Tools (xcode-select --install)'
[ -n "$VERSION" ] || VERSION="$(head -n 1 "$HERE/VERSION" 2>/dev/null || true)"
VERSION="${VERSION#v}"
printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || die "not a version: '$VERSION'"
# CFBundleVersion is numbers only.
BUNDLE_VERSION="${VERSION%%-*}"

# SMAppService (Open This Menu at Login) is macOS 13. Pi Web itself and Pi Agent.command do not need the app.
MIN_MACOS=13.0
SRC="$HERE/macos/tray"
APP="$OUT/Pi Agent.app"
mkdir -p "$OUT"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

say "swiftc $TARGET-apple-macos$MIN_MACOS ($(swiftc --version 2>&1 | head -n 1))"
swiftc -O -swift-version 5 -target "$TARGET-apple-macos$MIN_MACOS" -o "$APP/Contents/MacOS/PiAgent" "$SRC"/*.swift
lipo -archs "$APP/Contents/MacOS/PiAgent" | grep -qx "$TARGET" || die "the binary is not $TARGET: $(lipo -archs "$APP/Contents/MacOS/PiAgent")"

cp -R "$SRC/en.lproj" "$SRC/zh-Hant.lproj" "$APP/Contents/Resources/"
for table in "$APP"/Contents/Resources/*.lproj/Localizable.strings; do
  plutil -lint "$table" >/dev/null || die "not a valid strings table: $table"
done
cp "$SRC/THIRD_PARTY_NOTICES" "$APP/Contents/Resources/THIRD_PARTY_NOTICES"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Pi Agent</string>
  <key>CFBundleDisplayName</key><string>Pi Agent</string>
  <key>CFBundleIdentifier</key><string>io.woowtech.pi-agent.menu</string>
  <key>CFBundleExecutable</key><string>PiAgent</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUNDLE_VERSION</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hant</string></array>
  <key>NSHumanReadableCopyright</key><string>Pi Agent maintainers. Menu forked from pi-web (MIT, Copyright (c) 2026 agegr): Contents/Resources/THIRD_PARTY_NOTICES</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null || die 'Info.plist is not valid'

# Extended attributes (quarantine, Finder info) would break the seal once the bundle is copied or packaged.
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP" || die 'the ad-hoc signature does not verify'
say "$APP ($TARGET, $VERSION, ad-hoc signed)"
