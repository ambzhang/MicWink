#!/bin/bash
set -euo pipefail
bundle="${1:?Supply the path to the app bundle}"
base="$bundle/Contents"
for path in MacOS/MeetingNotes Library/LoginItems/MeetingKeys.app/Contents/MacOS/MeetingKeys Helpers/SujiASR Helpers/SujiParaformer Frameworks/whisper.framework/Versions/A/whisper Frameworks/libonnxruntime.dylib Frameworks/libsherpa-onnx-c-api.dylib; do
  test -f "$base/$path" || { echo "Missing $path" >&2; exit 1; }
done
# Keep the Ventura compatibility guarantee independent of the build settings.
check_minimum() {
  local version
  version="$(/usr/libexec/PlistBuddy -c "Print :$2" "$base/$1")"
  [[ "$version" == 13.0 ]] || { echo "$1 declares $2=$version, expected 13.0" >&2; exit 1; }
}
check_minimum Info.plist LSMinimumSystemVersion
check_minimum Library/LoginItems/MeetingKeys.app/Contents/Info.plist LSMinimumSystemVersion
check_minimum Frameworks/whisper.framework/Versions/A/Resources/Info.plist MinimumOSVersion
count=0
while IFS= read -r -d '' file; do
  [[ "$(file -b "$file")" == *Mach-O* ]] || continue
  lipo "$file" -verify_arch arm64 x86_64
  for arch in x86_64 arm64; do
    otool -arch "$arch" -L "$file" | tail -n +2 | awk '$1 !~ /^(@rpath\/|@loader_path\/|@executable_path\/|\/System\/Library\/|\/usr\/lib\/)/ {print "Nonportable dependency: "$1; bad=1} END {exit bad}'
    otool -arch "$arch" -l "$file" | awk -v name="$file ($arch)" '
      $1=="cmd" {legacy=($2=="LC_VERSION_MIN_MACOSX")}
      $1=="minos" || (legacy && $1=="version") {
        seen=1
        split($2,v,".")
        if (v[1]+0 > 13 || (v[1]+0 == 13 && (v[2]+0 > 0 || v[3]+0 > 0))) {
          print name " requires macOS " $2 ", expected 13.0 or earlier" > "/dev/stderr"
          exit 1
        }
      }
      END {if (!seen) { print name " lacks minimum OS metadata" > "/dev/stderr"; exit 1 }}'
  done
  count=$((count + 1))
  echo "Universal  ${file#"$base/"}"
done < <(find "$base" -type f -print0)
test "$count" -ge 7
codesign --verify --deep --strict --all-architectures "$bundle"
echo "$count Mach-O files verified"
