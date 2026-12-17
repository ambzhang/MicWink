"""Test bundled Paraformer and optionally test Whisper with its separately installed weights."""
from argparse import ArgumentParser
import json
import platform
import subprocess
from pathlib import Path
import re

parser = ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("models", type=Path, nargs="?", help="Optional directory containing installed Whisper weights")
args = parser.parse_args()
base = args.app.resolve() / "Contents"
resources = base / "Resources"
speech = resources / "probe.wav"
assets = resources / "Paraformer"
paraformer = assets / "paraformer-zh-int8.onnx"
tests = [("SujiParaformer", [paraformer, speech, assets / "tokens.txt", assets / "silero-vad.onnx"])]
if args.models:
    tests.append(("SujiASR", [args.models.resolve() / "ggml-base-q5_1.bin", speech, "zh"]))
for helper, arguments in tests:
    result = subprocess.run([base / "Helpers" / helper, *arguments], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=180)
    if result.returncode:
        raise SystemExit(f"{helper} failed ({result.returncode}): {result.stderr.decode(errors='replace')[-1000:]}")
    segments = json.loads(result.stdout)
    assert segments and all(0 <= row["start"] <= row["end"] and row["text"].strip() for row in segments)
    transcript = "".join(row["text"].strip() for row in segments)
    assert re.search(r"[会會][议議]", transcript) and re.search(r"[连連]接[测測][试試]", transcript), transcript
    print(f"{platform.machine()}  {helper}  {transcript}")
