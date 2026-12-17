# 第三方组件与模型来源

**简体中文** · [English](THIRD_PARTY.en.md)

项目原创代码采用 [Apache-2.0](LICENSE)。Git 源码树不附带识别权重、词表、第三方动态库或框架。各依赖和模型沿用其原有条款。请在下载、打包及分发前核对你所使用版本的许可和署名要求。校验值用于确认文件完整性。

## 本机转写

| 材料 | 取得方式和用途 | 核查依据 |
| --- | --- | --- |
| whisper.cpp 1.7.5 | 编译 CPU 转写框架，缓存中为上游源码归档 | [上游版本](https://github.com/ggml-org/whisper.cpp/tree/v1.7.5) · [MIT](macOS/LocalASR/LICENSE-whisper-cpp.txt) |
| sherpa-onnx-core 2.0.4 | 从 macOS universal2 wheel 提取 C API 和运行库 | [PyPI](https://pypi.org/project/sherpa-onnx-core/2.0.4/) · [Apache-2.0](macOS/LocalASR/LICENSE-sherpa-onnx.txt) |
| ONNX Runtime | 随 wheel 提供，保留第三方声明 | [许可](macOS/LocalASR/LICENSE-onnxruntime.txt) · [第三方说明](macOS/LocalASR/LICENSE-onnxruntime-third-party.txt) |
| Silero VAD | 检测语音片段，由准备脚本获取 | [下载说明](https://k2-fsa.github.io/sherpa/onnx/vad/silero-vad.html) · [MIT](macOS/LocalASR/LICENSE-silero-vad.txt) |
| Paraformer | 两端分别下载或导入识别权重和对应词表 | [来源记录](macOS/LocalASR/LICENSE-Paraformer-sources.txt) · [转换版本](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/tree/def027084691107096b5ebba69785756d63de6c5) · [FunASR 模型条款](https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE) |
| Whisper Base Q5_1 | Mac 版可选，不附带识别权重 | [转换仓库](https://huggingface.co/ggerganov/whisper.cpp) · [模型许可](macOS/LocalASR/LICENSE-Whisper-model.txt) |


[Mac 构建脚本](macOS/prepare.sh)和 [Windows 模型准备脚本](Windows/Prepare-Models.ps1) 给出具体来源和 SHA-256。Paraformer 的上游信息和转换版本见[来源记录](macOS/LocalASR/LICENSE-Paraformer-sources.txt)。模型的具体条件请同时核对原始发布页与转换版本，不能仅依据推理程序的许可推断。

## Windows 项目依赖

- [NAudio.Core 2.2.1](https://www.nuget.org/packages/NAudio.Core/2.2.1) 和 [NAudio.Wasapi 2.2.1](https://www.nuget.org/packages/NAudio.Wasapi/2.2.1) 用于音频读写及麦克风输入。
- [org.k2fsa.sherpa.onnx 2.0.4](https://www.nuget.org/packages/org.k2fsa.sherpa.onnx/2.0.4) 提供 .NET 识别接口。相关声明在 [Windows/Licenses](Windows/Licenses/)。
- [System.Security.Cryptography.ProtectedData 10.0.0](https://www.nuget.org/packages/System.Security.Cryptography.ProtectedData/10.0.0) 用于 Windows 凭据保护。构建使用 .NET 10 和 WPF。制作自包含安装包时请检查 NuGet 及运行时随附的第三方通知。

## 外部工具

命令行工具及模型服务由用户选择。它们的程序、账号、授权及调用额度均不包含在仓库内。测试和示例使用模拟接口与合成音频。请勿将私人语音或生产凭据作为测试材料提交。

## 桌面发布包

[桌面版下载](https://github.com/ambzhang/MicWink/releases/latest)提供内置 Paraformer 和 Silero VAD 的构建。Paraformer 来自阿里巴巴达摩院 FunASR（iic），转换版本与词表由 csukuangfj 发布。两端都随包提供来源及许可，存放在 Mac 应用内的 `Contents/Resources/Licenses` 或 Windows 版的 `Licenses` 目录。

Mac 发布包的连接测试短音频由 [MyShell AI 的 MeloTTS](https://github.com/myshell-ai/MeloTTS) 和 [sherpa-onnx 的 vits-melo-tts-zh_en 转换版](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models) 合成，未打包语音合成模型。源码本地构建默认使用系统语音生成测试样本。公开分发前请使用有分发授权的测试音。
