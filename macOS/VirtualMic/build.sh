#!/bin/bash
set -euo pipefail
mkdir -p "$1/Helpers"
clang -fobjc-arc -Os VirtualMic/MeetingMic.m -framework Foundation -framework AVFoundation -framework CoreAudio -Wl,-sectcreate,__TEXT,__info_plist,VirtualMic/Info.plist -o "$1/Helpers/MeetingMic"
codesign --force --sign - "$1/Helpers/MeetingMic"
