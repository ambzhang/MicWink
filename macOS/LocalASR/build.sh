#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; dest="$1"
mkdir -p "$dest/Helpers" "$dest/Frameworks" "$dest/Resources/Licenses"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$here/../Info.plist")"
flags=(-isysroot "$sdk" -arch arm64 -arch x86_64 "-mmacosx-version-min=$minimum")
vendor="$here/Vendor/whisper.framework/Versions/A"
framework="$dest/Frameworks/whisper.framework"
mkdir -p "$framework/Versions/A/Resources"
# Only the framework binary and runtime resources belong in a shipped app.
rm -f "$framework/Headers" "$framework/Modules"
rm -rf "$framework/Versions/A/Headers" "$framework/Versions/A/Modules"
cp "$vendor/whisper" "$framework/Versions/A/whisper"
cp "$vendor/Resources/Info.plist" "$framework/Versions/A/Resources/Info.plist"
ln -sfn A "$framework/Versions/Current"
ln -sfn Versions/Current/whisper "$framework/whisper"
ln -sfn Versions/Current/Resources "$framework/Resources"
codesign --force --sign - "$dest/Frameworks/whisper.framework"
clang++ "${flags[@]}" -fobjc-arc -std=c++17 -Os -F"$here/Vendor" "$here/Recognize.mm" -framework whisper -framework Foundation -framework AVFoundation -Wl,-rpath,@executable_path/../Frameworks -o "$dest/Helpers/SujiASR"
codesign --force --sign - "$dest/Helpers/SujiASR"
cp "$here"/LICENSE-*.txt "$dest/Resources/Licenses/"

# The app itself never links these libraries. Only the transcription helper loads them.
runtime="$here/Vendor/sherpa-onnx-core-2.0.4-macos-universal2.whl"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/suji-sherpa-build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
test "$(shasum -a 256 "$runtime" | cut -d' ' -f1)" = c2bbef7dd49e07cdab01de489a6e983c83bf49b70078474c65107f2b27361625
unzip -q "$runtime" 'sherpa_onnx/include/sherpa-onnx/c-api/c-api.h' 'sherpa_onnx/lib/libonnxruntime.dylib' 'sherpa_onnx/lib/libsherpa-onnx-c-api.dylib' -d "$scratch"
for library in libonnxruntime.dylib libsherpa-onnx-c-api.dylib; do
  lipo "$scratch/sherpa_onnx/lib/$library" -verify_arch arm64 x86_64
  cp "$scratch/sherpa_onnx/lib/$library" "$dest/Frameworks/$library"
  codesign --force --sign - "$dest/Frameworks/$library"
done
mkdir -p "$dest/Resources/Paraformer"
cp "$here/Paraformer/tokens.txt" "$here/Paraformer/silero-vad.onnx" "$dest/Resources/Paraformer/"
if [[ -n "${MICWINK_PARAFORMER_MODEL:-}" ]]; then
  staged="$scratch/paraformer-zh-int8.onnx"
  install -m 0644 "$MICWINK_PARAFORMER_MODEL" "$staged"
  (cd "$scratch" && LC_ALL=C shasum -a 256 -c "$here/Paraformer/model.sha256")
  mv -f "$staged" "$dest/Resources/Paraformer/paraformer-zh-int8.onnx"
fi
clang++ "${flags[@]}" -fobjc-arc -std=c++17 -Os -I"$scratch/sherpa_onnx/include" "$here/Paraformer.mm" -framework Foundation -L"$dest/Frameworks" -lsherpa-onnx-c-api -Wl,-rpath,@executable_path/../Frameworks -o "$dest/Helpers/SujiParaformer"
codesign --force --sign - "$dest/Helpers/SujiParaformer"
