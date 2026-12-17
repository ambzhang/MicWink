#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash prepare.sh
bash Tests/prepare-fixtures.sh
. ./toolchain.sh
work="$(mktemp -d "${TMPDIR:-/tmp}/meeting-qa.XXXXXX")"
app="$work/MeetingTests.app/Contents";mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/Info.plist"; /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.micwink.community.tests' "$app/Info.plist"
cp Resources/settings.* Tests/Fixtures/probe.wav Tests/Fixtures/*.mp4 "$app/Resources/"
cp -R Resources/*.lproj Resources/water "$app/Resources/"
swiftc "${swift_flags[@]}" -target "$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET" -D MICWINK_EXPERIMENTAL_IME -Osize -whole-module-optimization Sources/AppLanguage.swift Sources/Desktop.swift Sources/MediaImport.swift Sources/CLISetup.swift Sources/AutomaticMinutes.swift Sources/CardHost.swift Sources/MinutesReport.swift Sources/MinutesRevision.swift Sources/ReportExport.swift Sources/Provider.swift Sources/CLIDiscovery.swift Sources/GlassDialog.swift Sources/Store.swift Sources/Panel.swift Sources/Shortcut.swift Sources/LocalSpeech.swift Sources/DoubaoProbe.swift Sources/DoubaoHistory.swift Tests/MediaImportChecks.swift Tests/EnglishChecks.swift Tests/Checks.swift -o "$app/MacOS/MeetingNotes"
# Missing-model and installation cases run before the bundled-model check.
MICWINK_PARAFORMER_MODEL="" bash LocalASR/build.sh "$app"
codesign --force --sign - "$work/MeetingTests.app"
python3 Tests/backend.py "$work/port" & server=$!;trap 'kill "$server" 2>/dev/null || true' EXIT
for ((i=0;i<80;i++)); do test -s "$work/port" && break; sleep .05; done
"$app/MacOS/MeetingNotes" "$work" "$(cat "$work/port")" -MicWinkLanguage zh
"$app/MacOS/MeetingNotes" --english "$work/english" -MicWinkLanguage en

python3 - "$app/MacOS/MeetingNotes" "$work" <<'PYBENCH'
import subprocess,sys,time,statistics
times=[]
for n in range(3):
 start=time.monotonic()
 p=subprocess.Popen([sys.argv[1],'--startup-probe',sys.argv[2]+'/bench'],stdout=subprocess.PIPE)
 line=p.stdout.readline();times.append(time.monotonic()-start)
 assert line.strip()==b'FIRST_WINDOW' and p.wait()==0
print('Fresh process to native window (test bundle, current Mac, existing OS caches):', [round(t,3) for t in times], 'seconds')
PYBENCH
clang -fobjc-arc -Os Tests/HelperEvents.m -framework Cocoa -framework Carbon -o "$work/check-keys"
mkdir -p "$work/test-key-library"
"$work/check-keys" "$work/test-key-library"

python3 Tests/helper_launch.py "$work"

if [[ -n "${SUJI_QA_PARAFORMER:-}" ]]; then
  install -m 0644 "$SUJI_QA_PARAFORMER" "$app/Resources/Paraformer/paraformer-zh-int8.onnx"
  codesign --force --sign - "$work/MeetingTests.app"
  "$app/MacOS/MeetingNotes" --bundled-paraformer "$work/fresh-bundled-library"
fi
