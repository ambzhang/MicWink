#!/bin/bash
# The sibling cache is for offline builds. Source-only checkouts can fetch the same inputs.
set -euo pipefail
cd "$(dirname "$0")"
cache="${MICWINK_DEPS:-$PWD/../MicWink-deps}"
offline="${MICWINK_OFFLINE:-0}"
if [[ "${1:-}" == --offline ]]; then offline=1; fi
export LC_ALL=C
mkdir -p LocalASR/{Paraformer,Vendor} .build
work="$(mktemp -d "${TMPDIR:-/tmp}/micwink-deps.XXXXXX")"
trap 'rm -rf "$work"' EXIT
checksum_matches() {
  [[ -f "$1" ]] && [[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$2" ]]
}
get_dep() {
  local file="$1" hash="$2" url="$3" name="${1##*/}"
  if [[ -f "$file" ]]; then
    checksum_matches "$file" "$hash" || { echo "Unexpected SHA-256: $file. Move the file aside and retry." >&2; exit 1; }
    return
  fi
  if [[ -f "$cache/$name" ]]; then
    cp "$cache/$name" "$work/$name"
  elif [[ "$offline" == 1 ]]; then
    echo "Offline dependency missing: $cache/$name" >&2
    exit 1
  else
    echo "Downloading $name"
    curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 --connect-timeout 20 "$url" -o "$work/$name"
  fi
  checksum_matches "$work/$name" "$hash" || { echo "Unexpected SHA-256: $name" >&2; exit 1; }
  mv "$work/$name" "$file"
}
get_dep LocalASR/Vendor/sherpa-onnx-core-2.0.4-macos-universal2.whl \
  c2bbef7dd49e07cdab01de489a6e983c83bf49b70078474c65107f2b27361625 \
  https://files.pythonhosted.org/packages/89/fc/47f889c878dd6158ecef7b671b0eb33dc58c5e66fe6a1a482200ea8ed770/sherpa_onnx_core-2.0.4-py3-none-macosx_10_15_universal2.whl
get_dep LocalASR/Paraformer/tokens.txt \
  59aba8873a2ed1e122c25fee421e25f283b63290efbde85c1f01a853d83cb6e6 \
  https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/resolve/def027084691107096b5ebba69785756d63de6c5/tokens.txt
get_dep LocalASR/Paraformer/silero-vad.onnx \
  9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6 \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx
get_dep .build/whisper.cpp-1.7.5.zip \
  c55a5c6a6c403d6fc5cda9a167c7051008aea4db621c962d0a7a7e97e97e72ee \
  https://proxy.golang.org/github.com/ggerganov/whisper.cpp/@v/v1.7.5.zip
if [[ ! -s Resources/probe.wav ]]; then
  if [[ -n "${MICWINK_PROBE_WAV:-}" ]]; then
    cp "$MICWINK_PROBE_WAV" "$work/probe.wav"
  else
    /usr/bin/say -v "${MICWINK_VOICE:-Tingting}" -r 205 -o "$work/sample.aiff" '这是一段会议转写连接测试。'
    /usr/bin/afconvert -f WAVE -d LEI16@16000 -c 1 "$work/sample.aiff" "$work/probe.wav"
  fi
  test -s "$work/probe.wav"
  mv "$work/probe.wav" Resources/probe.wav
fi
binary=LocalASR/Vendor/whisper.framework/Versions/A/whisper
if [[ ! -s "$binary" || LocalASR/rebuild-whisper.sh -nt "$binary" || Info.plist -nt "$binary" || LocalASR/whisper.Info.plist -nt "$binary" ]]; then
  bash LocalASR/rebuild-whisper.sh "$PWD/.build/whisper.cpp-1.7.5.zip"
fi
