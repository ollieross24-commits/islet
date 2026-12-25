#!/bin/bash
# Builds dist/Islet.app. Needs a Mac with Xcode or the command line tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")/.."

arch="${ARCH:-arm64}"
app="dist/Islet.app"
contents="$app/Contents"

swift build -c release --arch "$arch" --product Islet
bin="$(swift build -c release --arch "$arch" --show-bin-path)/Islet"

rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
cp "$bin" "$contents/MacOS/Islet"
cp Resources/Info.plist "$contents/Info.plist"
# Numbered builds update themselves. A build without a number stays as it is.
plutil -replace CFBundleVersion -string "${BUILD_NUMBER:-0}" "$contents/Info.plist"
cp THIRD_PARTY.md "$contents/Resources/"

# The now playing helper. /usr/bin/perl loads this framework, the app never links it.
vendor="Vendor/mediaremote-adapter"
framework="$contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$framework/Versions/A/Resources"
clang -dynamiclib -arch "$arch" -mmacosx-version-min=14.0 -O2 -fobjc-arc -fvisibility=default \
    -I "$vendor/include" -I "$vendor/src" \
    "$vendor"/src/adapter/*.m "$vendor"/src/private/*.m "$vendor"/src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
    -o "$framework/Versions/A/MediaRemoteAdapter"
cat > "$framework/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
    <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
ln -s A "$framework/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$framework/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$framework/Resources"
cp "$vendor/bin/mediaremote-adapter.pl" "$contents/Resources/"

# App icon, drawn by the app itself.
iconset="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$iconset"
"$contents/MacOS/Islet" --render-icon "$iconset"
iconutil -c icns "$iconset" -o "$contents/Resources/AppIcon.icns"

codesign --force --sign - "$framework"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
