#!/bin/bash
# Usage: bash package.sh [output directory] [existing universal .app]
set -euo pipefail
project="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$project/dist}"
mkdir -p "$out"; out="$(cd "$out" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/micwink-dmg.XXXXXX")"
mount="$work/volume"
attached=0
cleanup(){
  if [[ "$attached" == 1 ]]; then
    hdiutil detach "$mount" -quiet || { echo "Unmount $mount before removing the temporary directory." >&2; return; }
  fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/image" "$mount"
app="$work/image/速纪.app"
if [[ $# -gt 1 ]]; then
  ditto "$2" "$app"
else
  model="${MICWINK_PARAFORMER_MODEL:-$HOME/Library/Application Support/MicWink Community/Models/paraformer-zh-int8.onnx}"
  if [[ ! -r "$model" ]]; then
    echo "Set MICWINK_PARAFORMER_MODEL to the Paraformer INT8 weights before packaging." >&2
    exit 1
  fi
  MICWINK_PARAFORMER_MODEL="$model" MEETING_OUTPUT="$app" bash "$project/build.sh"
fi
(cd "$app/Contents/Resources/Paraformer" && LC_ALL=C shasum -a 256 -c "$project/LocalASR/Paraformer/model.sha256")
bash "$project/Tests/verify-universal.sh" "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
name="速纪-$version-universal.dmg"
ln -s /Applications "$work/image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "速纪 $version" -srcfolder "$work/image" "$work/$name"
hdiutil verify "$work/$name"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$work/$name"
attached=1
test "$(readlink "$mount/Applications")" = /Applications
bash "$project/Tests/verify-universal.sh" "$mount/速纪.app"
if [[ -n "${MICWINK_QA_MODELS:-}" ]]; then
  python3 "$project/Tests/universal-asr.py" "$mount/速纪.app" "$MICWINK_QA_MODELS"
else
  python3 "$project/Tests/universal-asr.py" "$mount/速纪.app"
fi
hdiutil detach "$mount" -quiet
attached=0
mv -f "$work/$name" "$out/$name"
(cd "$out" && shasum -a 256 "$name" > "$name.sha256")
printf '已生成 %s/%s\n' "$out" "$name"
