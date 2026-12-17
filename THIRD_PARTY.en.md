# Dependencies and model sources

[简体中文](THIRD_PARTY.md) · **English**

Original MicWink code uses the [Apache License 2.0](LICENSE). Third-party components retain their own terms. The Git source tree excludes runtime binaries, speech weights and vocabularies. The build scripts pin the downloads and verify their SHA-256 hashes.

## Speech recognition

| Component | Purpose and source | Notices |
| --- | --- | --- |
| [whisper.cpp 1.7.5](https://github.com/ggml-org/whisper.cpp/tree/v1.7.5) | CPU transcription on Mac | [MIT](macOS/LocalASR/LICENSE-whisper-cpp.txt) |
| [sherpa-onnx-core 2.0.4](https://pypi.org/project/sherpa-onnx-core/2.0.4/) | C API and runtime from the macOS universal2 wheel | [Apache 2.0](macOS/LocalASR/LICENSE-sherpa-onnx.txt) |
| ONNX Runtime | Model execution | [License](macOS/LocalASR/LICENSE-onnxruntime.txt) · [Notices](macOS/LocalASR/LICENSE-onnxruntime-third-party.txt) |
| [Silero VAD](https://k2-fsa.github.io/sherpa/onnx/vad/silero-vad.html) | Voice activity detection by the Silero team | [MIT](macOS/LocalASR/LICENSE-silero-vad.txt) |
| [Paraformer](macOS/LocalASR/LICENSE-Paraformer-sources.txt) | Chinese recognition by Alibaba Group / DAMO Academy (FunASR, iic). [ONNX INT8 and matching vocabulary by csukuangfj](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/tree/def027084691107096b5ebba69785756d63de6c5) | [FunASR model agreement](https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE) |
| [Whisper Base Q5_1](https://huggingface.co/ggerganov/whisper.cpp) | Optional Mac download | [Model license](macOS/LocalASR/LICENSE-Whisper-model.txt) |

See the [macOS preparation script](macOS/prepare.sh) and [Windows model script](Windows/Prepare-Models.ps1) for pinned sources. Check the original model terms and the conversion notes before redistribution.

## Windows

- [NAudio.Core 2.2.1](https://www.nuget.org/packages/NAudio.Core/2.2.1) and [NAudio.Wasapi 2.2.1](https://www.nuget.org/packages/NAudio.Wasapi/2.2.1) handle audio and microphone input.
- [org.k2fsa.sherpa.onnx 2.0.4](https://www.nuget.org/packages/org.k2fsa.sherpa.onnx/2.0.4) provides .NET recognition bindings. See [Windows notices](Windows/Licenses/).
- [ProtectedData 10.0.0](https://www.nuget.org/packages/System.Security.Cryptography.ProtectedData/10.0.0) protects stored credentials. The self-contained build uses .NET 10 and WPF. Retain applicable runtime and NuGet notices when packaging.

## Desktop builds

The [desktop downloads](https://github.com/ambzhang/MicWink/releases/latest) include Paraformer and Silero VAD. Look in `Contents/Resources/Licenses` inside the Mac app or `Licenses` on Windows for notices and model attribution.

The Mac release uses a short synthetic Mandarin test clip generated with [MyShell AI's MeloTTS](https://github.com/myshell-ai/MeloTTS) and the [sherpa-onnx vits-melo-tts-zh_en conversion](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models). The voice synthesis model is excluded. Local source builds use a system voice by default. Use a sample cleared for redistribution when publishing a build.

CLI tools, accounts, API access and quotas are supplied by the user. Keep real meeting audio and production credentials out of tests and public reports.
