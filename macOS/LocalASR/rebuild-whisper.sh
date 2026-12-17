#!/bin/bash
# Rebuild the vendored CPU framework from the unmodified whisper.cpp v1.7.5 Go module archive.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
archive="${1:?Pass the path to github.com/ggerganov/whisper.cpp/@v/v1.7.5.zip}"
test "$(shasum -a 256 "$archive" | cut -d' ' -f1)" = c55a5c6a6c403d6fc5cda9a167c7051008aea4db621c962d0a7a7e97e97e72ee || { echo 'Unexpected source checksum' >&2; exit 1; }
tmp="$(mktemp -d "${TMPDIR:-/tmp}/micwink-whisper.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
unzip -q "$archive" -d "$tmp"
cd "$tmp/github.com/ggerganov/whisper.cpp@v1.7.5"
dest="$here/Vendor/whisper.framework/Versions/A"
mkdir -p "$dest/Headers" "$dest/Resources"
cp "$here/whisper.Info.plist" "$dest/Resources/Info.plist"
cp include/whisper.h ggml/include/*.h "$dest/Headers/"
framework="$here/Vendor/whisper.framework"
ln -sfn A "$framework/Versions/Current"
ln -sfn Versions/Current/Headers "$framework/Headers"
ln -sfn Versions/Current/Resources "$framework/Resources"
ln -sfn Versions/Current/whisper "$framework/whisper"
minimum="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$here/../Info.plist")"
flags=(-isysroot "$(xcrun --sdk macosx --show-sdk-path)" -arch arm64 -arch x86_64 "-mmacosx-version-min=$minimum")
# Same CPU path as Recognize.mm. Use Accelerate without the macOS 13.3+ LAPACK interface.
opt=(-O3 -DNDEBUG -DGGML_USE_CPU -DGGML_USE_ACCELERATE -D_DARWIN_C_SOURCE
     -Werror=unguarded-availability -Werror=unguarded-availability-new
     -Iinclude -Isrc -Iggml/include -Iggml/src -Iggml/src/ggml-cpu)
files=(ggml/src/{ggml.c,ggml-alloc.c,ggml-quants.c,ggml-backend.cpp,ggml-backend-reg.cpp,ggml-opt.cpp,ggml-threading.cpp,gguf.cpp}
       ggml/src/ggml-cpu/{ggml-cpu.c,ggml-cpu.cpp,ggml-cpu-aarch64.cpp,ggml-cpu-hbm.cpp,ggml-cpu-quants.c,ggml-cpu-traits.cpp,amx/amx.cpp,amx/mmq.cpp,binary-ops.cpp,unary-ops.cpp}
       src/whisper.cpp)
for f in "${files[@]}"; do
  echo "Compiling $f"
  case "$f" in
    *.c) cc=(clang -std=gnu11) ;;
    *.cpp) cc=(clang++ -std=c++17) ;;
  esac
  "${cc[@]}" "${flags[@]}" "${opt[@]}" -c "$f" -o "$tmp/${f##*/}.o"
done
clang++ "${flags[@]}" -dynamiclib -install_name @rpath/whisper.framework/Versions/Current/whisper \
  "$tmp"/*.o -framework Accelerate -o "$tmp/whisper"
strip -x "$tmp/whisper"
lipo "$tmp/whisper" -verify_arch arm64 x86_64
install -m 755 "$tmp/whisper" "$dest/whisper"
/usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $minimum" -c "Set :DTSDKName macosx$(xcrun --sdk macosx --show-sdk-version)" "$dest/Resources/Info.plist"
