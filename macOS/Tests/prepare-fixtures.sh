#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
. ./toolchain.sh
scratch="$(mktemp -d "${TMPDIR:-/tmp}/micwink-video.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p Tests/Fixtures
# The chunk boundary and cold-start tests expect a third second of audio.
# Different system speech voices generate different lengths. Pad only the QA copy.
python3 - <<'PY'
import wave
with wave.open("Resources/probe.wav", "rb") as source:
    if (source.getframerate(), source.getsampwidth(), source.getnchannels()) != (16000, 2, 1):
        raise SystemExit("Expected mono PCM 16 kHz 16-bit probe.wav")
    pcm = source.readframes(source.getnframes())
if len(pcm) <= 32000:
    raise SystemExit("Synthetic probe.wav must contain at least one second of speech")
with wave.open("Tests/Fixtures/probe.wav", "wb") as target:
    target.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
    target.writeframes(pcm.ljust(43040 * 2, bytes(1)))
PY
/usr/bin/afconvert -f WAVE -d LEI16@48000 -c 2 Tests/Fixtures/probe.wav "$scratch/stereo.wav"
/usr/bin/afconvert -f m4af -d aac "$scratch/stereo.wav" "$scratch/sample.m4a"
swiftc "${swift_flags[@]}" -parse-as-library Tests/MakeFixtures.swift -o "$scratch/fixture"
"$scratch/fixture" "$scratch"
cp "$scratch/"*.mp4 Tests/Fixtures/
