#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash prepare.sh
bundle="${MEETING_OUTPUT:-./速纪.app}"
app="$bundle/Contents"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/micwink-main.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$app/MacOS" "$app/Resources"
. ./toolchain.sh
sdk="$(xcrun --sdk macosx --show-sdk-path)"
helper="$app/Library/LoginItems/MeetingKeys.app/Contents"
mkdir -p "$helper/MacOS" "$helper/Resources"
cp Resources/Recorder.icns "$helper/Resources/"
cp -R Helper/*.lproj "$helper/Resources/"
clang -isysroot "$sdk" -arch arm64 -arch x86_64 "-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc -Os Helper/MeetingKeys.m -framework Cocoa -framework Carbon -o "$helper/MacOS/MeetingKeys"
strip -x "$helper/MacOS/MeetingKeys"
cp Helper/Info.plist "$helper/Info.plist"
codesign --force --sign - "$app/Library/LoginItems/MeetingKeys.app"
for arch in arm64 x86_64; do
  swiftc "${swift_flags[@]}" -sdk "$sdk" -target "$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -Osize -whole-module-optimization Sources/*.swift -o "$scratch/$arch" -framework AVFoundation -framework WebKit -framework Carbon -framework Security -framework AppKit -framework ServiceManagement
done
lipo -create "$scratch/arm64" "$scratch/x86_64" -output "$app/MacOS/MeetingNotes"
strip -x "$app/MacOS/MeetingNotes"
bash LocalASR/build.sh "$app"
# Remove the retired experimental driver helper when rebuilding an older app.
rm -f "$app/Helpers/MeetingMic"
cp Info.plist "$app/Info.plist"
cp Resources/settings.* Resources/Recorder.icns Resources/probe.wav "$app/Resources/"
cp -R Resources/*.lproj Resources/water "$app/Resources/"
codesign --force --sign - "$bundle"
bash Tests/verify-universal.sh "$bundle"
