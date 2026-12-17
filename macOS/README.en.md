# MicWink for macOS · 0.1.46

[简体中文](README.md) · **English** · [User guide](USER_GUIDE.en.md) · [Project home](../README.en.md)

This native Swift and AppKit client uses WebKit for settings. It records meetings, imports audio and video, transcribes with Paraformer, Whisper or an API, and exports editable minutes as HTML, PDF or Markdown. The minutes provider is configured independently.

## Build a universal app

Target macOS 13 or later on Intel or Apple silicon. Install Xcode or Command Line Tools, Python 3 and a Chinese system voice. The reference environment uses an Intel Mac, Swift 6.0.3 in Swift 5 mode and the macOS 15.2 SDK. Compiling requires no provider account, private recording, developer certificate or speech recognition weights.

Run from the `macOS` directory.

```bash
bash build.sh
open ./速纪.app
```

The app is signed locally and left in this directory. The build verifies the deployment target, dependencies and two architectures of seven Mach-O files. It does not install the app. Keep it separate from an existing copy named 速纪.app and avoid conflicting global shortcuts. This build does not carry a Developer ID signature or Apple notarization.

## Build without network access

The first build normally downloads four files over HTTPS and checks their SHA-256 digests. To build offline, populate one cache directory with the names below. Refer to [prepare.sh](prepare.sh) for exact URLs, cache names and checksums.

- `whisper.cpp-1.7.5.zip`
- `sherpa-onnx-core-2.0.4-macos-universal2.whl`
- `silero-vad.onnx`
- `tokens.txt`

```bash
MICWINK_OFFLINE=1 MICWINK_DEPS="/path/to/cache" bash build.sh
```

`MICWINK_OFFLINE` controls dependency retrieval only. Runtime data flow depends on the selected service. See the [user guide](USER_GUIDE.en.md) and [dependency notes](../THIRD_PARTY.en.md).

## Test

```bash
bash Tests/verify-universal.sh ./速纪.app
MICWINK_OFFLINE=1 bash Tests/run.sh
```

The full suite needs an interactive desktop. It uses temporary data, synthetic audio, generated test videos, mock loopback services and a CLI fixture. It opens test windows and exercises the shortcut helper. Run it outside active meetings. To include tests with real speech models, set either or both variables before running the suite.

```bash
export SUJI_QA_PARAFORMER="/path/to/model.int8.onnx"
export SUJI_QA_MODEL="/path/to/ggml-base-q5_1.bin"
```

## Packaging

- `Sources/` contains the app, `Resources/` the settings UI and artwork, `Helper/` the shortcut login item and `LocalASR/` the recognition executables and notices.
- The local test build uses `say` to synthesize a sample. Run `say -v '?'` and set `MICWINK_VOICE` if Tingting is unavailable. For distribution, prepare a redistributable 16 kHz mono 16-bit PCM WAV of “这是一段会议转写连接测试” and set `MICWINK_PROBE_WAV` before the first build. Do not use real meeting audio. Start from a fresh directory to avoid reusing a cached sample.
- Check the model terms and use [the pinned INT8 version](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/tree/def027084691107096b5ebba69785756d63de6c5). The script checks [model.sha256](LocalASR/Paraformer/model.sha256), mounts the image, runs recognition and unmounts it. The DMG is written to `dist/`.

```bash
MICWINK_PARAFORMER_MODEL="/path/to/model.int8.onnx" bash package.sh
```

## Experimental and legacy files

The standard build excludes the old virtual input helper and does not enable `MICWINK_EXPERIMENTAL_IME`. The test build includes simulated availability and cancellation checks. Legacy dictation records can still be read. The current recording screen is drawn by `Sources/Panel.swift`. The older HTML recorder is retained for reference.
