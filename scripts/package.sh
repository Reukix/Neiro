#!/bin/bash
#
# Builds a release Neiro.app bundle (Dock identity, bundle id dev.neiro.macos) into dist/.
# Usage: scripts/package.sh [--debug] [--intel] [--universal] [--open]
#   --debug      a debug build instead, dist/Neiro-dev.app (dev.neiro.macos.dev), with the dev harness MCP
#                server on 127.0.0.1:47811 (see .mcp.json)
#   --intel      the app for Intel Macs (x86_64) instead of Apple silicon; runs here under Rosetta.
#   --universal  compile both arm64 and x86_64 slices before slicing out the target architecture.
#
set -euo pipefail
cd "$(dirname "$0")/.."

DIST="dist"

CONFIG=release
OPEN=false
ARCH="$(uname -m)"  # the app's architecture (arm64 on Apple silicon)
BUILD_ARCHS=""      # defaults to single-arch $ARCH for fast local builds without x86_64 deprecation warnings
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG=debug ;;
        --open) OPEN=true ;;
        --intel) ARCH=x86_64 ;;
        --arm64) ARCH=arm64 ;;
        --universal) BUILD_ARCHS="--arch arm64 --arch x86_64" ;;
        *) echo "unknown option $arg" >&2; exit 1 ;;
    esac
done
[ -z "$BUILD_ARCHS" ] && BUILD_ARCHS="--arch $ARCH"
# A debug build is Neiro-dev, an app of its own (below): its bundle, executable and name.
APP_NAME="Neiro"
[ "$CONFIG" = debug ] && APP_NAME="Neiro-dev"
APP="$DIST/$APP_NAME.app"

echo "▸ Building ${CONFIG} (${ARCH})…"
# SwiftPM links through clang with --sysroot, which leaves clang without the SDK's version, so the binary
# records the deployment target (15.0) as its SDK and macOS 26 lays the window out as an old app's: the
# window's buttons above the toolbar's line. -isysroot gives clang the SDK, and the binary its version.
SDK="$(xcrun --sdk macosx --show-sdk-path)"
# shellcheck disable=SC2086   # BUILD_ARCHS is a list of flags, split on purpose
swift build -c "$CONFIG" $BUILD_ARCHS -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$SDK"
# shellcheck disable=SC2086
RELEASE_DIR="$(swift build -c "$CONFIG" $BUILD_ARCHS --show-bin-path)"
# A binary's $ARCH slice, from a universal binary or a single one. ditto --arch writes nothing, and still
# succeeds, when the binary hasn't got it: hence the check.
slice() { ditto --arch "$ARCH" "$1" "$2" && [ -f "$2" ] || { echo "$1 has no $ARCH" >&2; exit 1; }; }

echo "▸ Assembling $APP_NAME.app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

slice "$RELEASE_DIR/Neiro" "$APP/Contents/MacOS/$APP_NAME"
cp "Packaging/Info.plist"   "$APP/Contents/Info.plist"
# The icon: Moonlit Listening Cat, with Light, Dark and Tinted appearances in AppIcon.icon compiled by actool
# into Assets.car + AppIcon.icns. Falls back to the 1024 px master via iconutil when Xcode (actool) isn't installed.
ICON_COMPOSER="Assets/AppIcon/AppIcon.icon"
ICON="Assets/AppIcon/neiro-icon-1024.png"
if [ -d "$ICON_COMPOSER" ] && xcrun --find actool >/dev/null 2>&1; then
    echo "▸ Compiling AppIcon.icon (Light & Dark)…"
    ICON_PLIST="$(mktemp)"
    xcrun actool "$ICON_COMPOSER" \
        --compile "$APP/Contents/Resources" \
        --output-format human-readable-text --warnings --errors \
        --output-partial-info-plist "$ICON_PLIST" \
        --app-icon AppIcon --include-all-app-icons \
        --enable-on-demand-resources NO \
        --target-device mac --minimum-deployment-target 15.0 --platform macosx >/dev/null
    rm -f "$ICON_PLIST"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
elif [ -f "$ICON" ]; then
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$ICON" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        sips -z $((size * 2)) $((size * 2)) "$ICON" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

# SwiftPM resource bundles (YTMKit's challenge solver JS, etc.) go in Contents/Resources, the signed
# app-bundle resource area.
for bundle in "$RELEASE_DIR"/*.bundle; do
    [ -e "$bundle" ] || continue
    [[ "$bundle" == *Tests.bundle ]] && continue   # test fixtures, there when tests were built alongside
    cp -R "$bundle" "$APP/Contents/Resources/"
done
# The app looks for them there (ChallengeSolver.resources); without them it can't play.
[ -d "$APP/Contents/Resources/Neiro_YTMKit.bundle" ] || { echo "YTMKit's resources are missing" >&2; exit 1; }

# Localization tables (.lproj) go directly in Contents/Resources so Bundle.main resolves them natively.
for lproj in Sources/Neiro/Resources/*.lproj; do
    [ -d "$lproj" ] || continue
    cp -R "$lproj" "$APP/Contents/Resources/"
done

# The release workflow passes the tag; local builds default to the latest tag so a dev build
# doesn't look outdated to the update checker. No reachable tag (a shallow CI checkout) → unstamped.
if [ -z "${VERSION:-}" ]; then
    VERSION="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    VERSION="${VERSION#v}"
fi
if [ -n "${VERSION:-}" ]; then
    echo "▸ Stamping version ${VERSION}…"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"
fi

# A debug build is an app of its own, Neiro-dev. Under the released id it would be the installed Neiro
# to macOS: the two would share, and fight over, notifications and settings. Its update checker is off.
if [ "$CONFIG" = debug ]; then
    echo "▸ Naming it Neiro-dev (dev.neiro.macos.dev)…"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.neiro.macos.dev" -c "Set :CFBundleExecutable Neiro-dev" \
        -c "Set :CFBundleName Neiro-dev" -c "Set :CFBundleDisplayName Neiro-dev" "$APP/Contents/Info.plist"
fi

# The Keychain ties the saved session to the signing team: an Apple Development certificate (free
# with an Apple ID, made in Xcode › Settings › Accounts) keeps it the same app from build to build,
# so it stops asking after every rebuild. Without a team, it's tied to the exact build. Failing that,
# a self-signed "Neiro Development" identity; then ad hoc (CI, a fresh Mac). NEIRO_SIGN_IDENTITY overrides.
APPLE_DEV="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
IDENTITY="${NEIRO_SIGN_IDENTITY:-${APPLE_DEV:-Neiro Development}}"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    echo "▸ Code signing (${IDENTITY})…"
else
    echo "▸ Code signing (ad-hoc)…"
    IDENTITY=-
fi
codesign --force --sign "$IDENTITY" "$APP"

echo "▸ Verifying signature…"
codesign --verify --strict "$APP"

echo "✓ Built $APP"
codesign -dv "$APP" 2>&1 | sed 's/^/    /' || true

if $OPEN; then
    echo "▸ Launching…"
    open "$APP"
fi
