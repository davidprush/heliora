#!/bin/zsh
# Builds dist/Heliora.app, signs it ad hoc and packs it into a DMG with its checksums. DMGs of other versions in dist/ are left alone.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
DIST="$ROOT/dist"
APP="$DIST/Heliora.app"
VERSION="1.16.0"
RELEASE="$VERSION"
BUILD="31"
NAME="Heliora-$RELEASE-build$BUILD.dmg"
DMG="$DIST/$NAME"
SUMS="$DIST/SHA256SUMS-$RELEASE-build$BUILD.txt"
JOBS="${JOBS:-2}"
cd "$ROOT"

# Source paths compiled into messages must not name the machine that built them.
FLAGS=(-Xcc "-ffile-prefix-map=$ROOT=." -Xcxx "-ffile-prefix-map=$ROOT=.")
swift build -c release -j "$JOBS" --product HelioraApp "${FLAGS[@]}"
BIN="$(swift build -c release --show-bin-path "${FLAGS[@]}")"

rm -rf "$APP" "$DMG" "$DMG.sha256" "$SUMS"
RES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$BIN/HelioraApp" "$APP/Contents/MacOS/Heliora"
# Local symbols carry build paths and are not needed at run time.
strip -S -x "$APP/Contents/MacOS/Heliora"

cp -R "$BIN/mlx-swift_Cmlx.bundle" "$RES/"
test -s "$RES/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib"
cp -R Resources/Earth Resources/Relief Resources/Shaders Resources/Sky "$RES/"
# The shader files form one program, in this order.
SHADERS="$(mktemp -d)"
for f in TerrainField Materials Heliora Ship Exhaust Atmosphere Rings Grains Terrain Stations Cockpit Sky Finish; do cat "Resources/Shaders/$f.metal"; echo; done > "$SHADERS/Heliora.metal"
xcrun -sdk macosx metal -std=metal3.2 -mmacosx-version-min=15.0 -Wall -Wextra -Werror -O2 -o "$RES/Heliora.metallib" "$SHADERS/Heliora.metal"
rm -rf "$SHADERS"
cp Resources/Heliora.icns "$RES/"
cp LICENSE NOTICE "$RES/"
cp -R LICENSES "$RES/"
test "$(ls "$RES/LICENSES"/*.txt | wc -l)" -eq "$(ls LICENSES/*.txt | wc -l)"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>Heliora</string>
    <key>CFBundleExecutable</key><string>Heliora</string>
    <key>CFBundleIconFile</key><string>Heliora</string>
    <key>CFBundleIdentifier</key><string>com.heliora.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Heliora</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>GCSupportsControllerUserInteraction</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.simulation-games</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 David P. Rush. MIT License.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"

xattr -cr "$APP"
chmod -R u+rwX,go+rX,go-w "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
test "$(lipo -archs "$APP/Contents/MacOS/Heliora")" = "arm64"
if grep -rlaF -e "$HOME" -e "$ROOT" "$APP"; then
    echo "The app contains a path from this Mac." >&2
    exit 1
fi

SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
mkdir "$SCRATCH/volume"
ditto "$APP" "$SCRATCH/volume/Heliora.app"
ln -s /Applications "$SCRATCH/volume/Applications"
# Converting a finished image leaves no superseded chunks in the file.
hdiutil create -volname Heliora -srcfolder "$SCRATCH/volume" -format UDRO "$SCRATCH/plain.dmg"
hdiutil convert "$SCRATCH/plain.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
hdiutil verify "$DMG"
(cd "$DIST" && shasum -a 256 "$NAME" | tee "$NAME.sha256" && shasum -a 256 "$NAME" > "$SUMS")
stat -f "%z bytes" "$DMG"
