# 本机中文录音转写

速纪主程序仅在处理录音时启动 SujiASR。辅助程序使用 CPU 读取 16 kHz 单声道 PCM，每次接收一份不超过六分钟的 WAV，并返回带起止时间的 JSON。录音文件留在本机，主程序负责简体转换、时间偏移、保存进度和逐字稿。

## 来源

- [whisper.cpp v1.7.5](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.7.5)。保留官方头文件，使用对应版本源码重编 CPU 版通用框架以支持 macOS 13.0。框架仅链接系统 Accelerate 和基础运行库。首次构建由 prepare.sh 准备源码并构建框架。
  - 如需重新生成，下载 [v1.7.5 源码 ZIP](https://proxy.golang.org/github.com/ggerganov/whisper.cpp/@v/v1.7.5.zip)，在项目根目录执行 `bash LocalASR/rebuild-whisper.sh /path/to/v1.7.5.zip`。脚本验证归档 SHA-256 并提取头文件，并按主应用最低系统版本构建 Intel 和 Apple 芯片的动态库。随后执行 `bash build.sh` 签名并检查。
- [多语言 Whisper base Q5_1 权重](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-base-q5_1.bin)。文件大小为 59,707,625 字节，SHA-256 为 `422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898`。通过设置下载或导入时，校验通过才会安装。
- 两份 MIT 许可证随应用放入 Contents/Resources/Licenses。

## 验证

执行项目的 Tests/run.sh，设置环境变量 SUJI_QA_MODEL 为已下载权重的路径，可在隔离资料目录中实际识别内置的中文合成语音，并验证断点时间偏移、会议归档和错误模型拒绝。测试不会使用真实会议。

## Paraformer

SujiParaformer 通过 sherpa-onnx C API 运行 Paraformer INT8 和 Silero VAD。主程序在转写时启动辅助进程，按音频时间保存片段。使用 package.sh 制作的包可随附 Paraformer INT8 权重。在未打包权重的开发构建中，仍可从设置下载或导入。应用随附与权重相匹配的词表、人声检测模型和同时包含 arm64 和 x86_64 的动态库。

- 构建依赖为 [sherpa-onnx-core 2.0.4 的 macOS universal2 wheel](https://pypi.org/project/sherpa-onnx-core/2.0.4/)。构建脚本校验归档，保留 C API 和 ONNX Runtime 的两种架构。用户机器运行时无需 Python。
- 词表和识别权重取自 [Paraformer 转换模型的固定版本](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/tree/def027084691107096b5ebba69785756d63de6c5)。Silero VAD 来自 [sherpa-onnx 的 16 kHz 版本](https://k2-fsa.github.io/sherpa/onnx/vad/silero-vad.html)。
- 测试时可将 SUJI_QA_PARAFORMER 指向下载的 model.int8.onnx，以验证模型导入、重新转写、旧稿备份和会议历史读回。

打包时运行 `bash package.sh`，默认读取本机已安装的 Paraformer 权重。也可用 `MICWINK_PARAFORMER_MODEL` 指定同一份 ONNX 文件。打包会校验 SHA-256，并用随包的权重实际识别内置测试音频。
