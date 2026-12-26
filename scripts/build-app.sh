#!/bin/bash
# Builds build/Corbel.app (ad-hoc signed).
#   ARCHS="arm64 x86_64" scripts/build-app.sh   -> universal binary (what the release workflow ships)
#   VERSION=1.2.3 overrides the VERSION file.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
VERSION="${VERSION:-$(tr -d '[:space:]' < VERSION)}"
ARCHS="${ARCHS:-$(uname -m)}"
APP=build/Corbel.app
VENDOR=Vendor/mediaremote-adapter
FRAMEWORK="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$FRAMEWORK/Versions/A/Resources"
arch_flags=() clang_flags=()
for arch in $ARCHS; do arch_flags+=(--arch "$arch"); clang_flags+=(-arch "$arch"); done

mkdir -p "$APP/Contents/Helpers" "$APP/Contents/Library/LaunchDaemons"
swift build -c release --product Corbel "${arch_flags[@]}"
swift build -c release --product CorbelCharge "${arch_flags[@]}"
swift build -c release --product CorbelLid "${arch_flags[@]}"
bin="$(swift build -c release "${arch_flags[@]}" --show-bin-path)"
cp "$bin/Corbel" "$APP/Contents/MacOS/Corbel"
cp "$bin/CorbelCharge" "$bin/CorbelLid" "$APP/Contents/Helpers/"
strip -x "$APP/Contents/MacOS/Corbel" "$APP/Contents/Helpers/CorbelCharge" "$APP/Contents/Helpers/CorbelLid"
cp Resources/io.github.mrhakan.corbel.charge.plist "$APP/Contents/Library/LaunchDaemons/"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

clang -dynamiclib -fobjc-arc -fvisibility=default -O2 -mmacosx-version-min=14.0 "${clang_flags[@]}" \
  -I"$VENDOR/include" -I"$VENDOR/src" "$VENDOR"/src/{adapter,private,utility}/*.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter -o "$FRAMEWORK/Versions/A/MediaRemoteAdapter"
cat > "$FRAMEWORK/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
  <key>CFBundleName</key><string>MediaRemoteAdapter</string>
  <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
ln -s A "$FRAMEWORK/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FRAMEWORK/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FRAMEWORK/Resources"
cp "$VENDOR/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"
cp "$VENDOR/LICENSE" "$APP/Contents/Resources/mediaremote-adapter-LICENSE.txt"

codesign --force --sign - "$FRAMEWORK"
codesign --force --sign - --identifier io.github.mrhakan.corbel.charge "$APP/Contents/Helpers/CorbelCharge"
codesign --force --sign - --identifier io.github.mrhakan.corbel.lid "$APP/Contents/Helpers/CorbelLid"
codesign --force --sign - ${CODESIGN_FLAGS:-} "$APP"
echo "Built $APP $VERSION ($(lipo -archs "$APP/Contents/MacOS/Corbel"))"
