# 速纪 macOS · 0.1.46

**简体中文** · [English](README.en.md) · [使用说明](使用说明.txt) · [项目首页](../README.md)

原生 Swift / AppKit 应用，使用系统 WebKit 展示设置。可以录音、导入单个音视频文件、生成逐字稿、编辑纪要，并导出 HTML、PDF 和 Markdown。转写可用本机 Paraformer、Whisper 或自选 API。生成纪要需要另外配置命令行工具或 API。

## 在 Mac 上构建

目标为 macOS 13.0 及以上，包含 Apple 芯片和 Intel 两种架构。准备 Xcode 或 Command Line Tools、Python 3、系统语音和音频工具。开发环境为 macOS 14 的 Intel Mac，使用 Swift 6.0.3 的 Swift 5 语言模式和 macOS 15.2 SDK。无需开发证书、真实账号、会议文件或识别权重。

以下命令均在仓库的 `macOS` 子目录运行。

```bash
bash build.sh
```

首次构建通过 HTTPS 获取四个依赖，校验 SHA-256 后使用。详见[第三方组件](../THIRD_PARTY.md)。本地已有完整缓存时可离线构建。

```bash
MICWINK_OFFLINE=1 MICWINK_DEPS="/path/to/cache" bash build.sh
```

缓存目录中放入下列文件。上游文件名与缓存名可能不同，请按 [prepare.sh](prepare.sh) 的地址和校验值准备。

- `whisper.cpp-1.7.5.zip`
- `sherpa-onnx-core-2.0.4-macos-universal2.whl`
- `silero-vad.onnx`
- `tokens.txt`

编译输出在源码目录下的 `速纪.app`。脚本会在本地临时签名，并验证 7 个 Mach-O 文件的双架构、依赖路径和系统版本。不会自动安装。如需启动，可在这个目录运行 `open ./速纪.app`。应用名和正式版相同，**请勿覆盖正式版**，也不要同时注册相同的全局快捷键。此构建未经 Developer ID 签名和 Apple 公证。

### 首次使用

1. 先在引导页配置纪要模型，测试通过后保存。建议用测试账号或可信的自建服务。连接测试和工具登录可能需要网络。
2. 打开「模型配置 → 录音转写」，选择 Paraformer 或 Whisper，下载或导入对应权重并测试。仓库不附带这两套识别权重。已有模型时可以离线导入。应用使用 [LocalSpeech.swift](Sources/LocalSpeech.swift) 中的摘要校验版本。
3. 检查「会议历史」的自动处理开关。默认保留的录音会在结束 5 秒后尝试自动处理，主动导入文件也会触发处理。建议先用无敏感内容的合成样本。
4. 点击麦克风或按 ⌥R 开始和结束录音。首次使用需要允许麦克风。参见 [使用说明](使用说明.txt)。

源码版使用 `local.micwink.community.desktop`、独立快捷键助手标识和独立钥匙串服务名，数据写入 `~/Library/Application Support/MicWink Community/`。不会自动迁移正式版数据。所选第三方 CLI 仍可使用当前 macOS 用户已有的环境和登录凭据。录音在用户磁盘上以明文保存，注意备份和系统账户权限。选择外部转写服务时音频可能发给该服务，配置外部纪要模型时逐字稿、提示词或编辑内容可能发送给该模型。**构建时的离线开关仅限制构建依赖下载，运行时的数据流向取决于所选工具和服务。**

## 验证

```bash
bash Tests/verify-universal.sh ./速纪.app
MICWINK_OFFLINE=1 bash Tests/run.sh
```

测试需要可用的桌面会话，使用系统语音合成的样本、临时测试目录、本机模拟 HTTP 服务及测试 CLI。会创建短暂的测试窗口、测试快捷键和启动测试助手。请勿在录制重要会议时运行。默认跳过需要权重的测试。要覆盖真实离线转写，可把下面两项改成你已有的文件路径，单独按需设置。

```bash
export SUJI_QA_PARAFORMER="/path/to/model.int8.onnx"
export SUJI_QA_MODEL="/path/to/ggml-base-q5_1.bin"
MICWINK_OFFLINE=1 bash Tests/run.sh
```

## 维护和打包

- `prepare.sh` 校验依赖，用 `say` 合成「这是一段会议转写连接测试」，并从源码构建 whisper.cpp 的 CPU 版本。若本机没有 Tingting，使用 `say -v '?'` 查看已有中文语音，用 `MICWINK_VOICE` 指定。也可以在首次构建前设置 `MICWINK_PROBE_WAV` 指向相同句子的 16 kHz、16 位、单声道 PCM WAV 合成样本。该样本会进入应用，严禁使用私人音频。测试视频由 `Tests/MakeFixtures.swift` 临时生成。
- `Sources/` 负责录音、会议历史、转写和纪要。`Helper/` 负责登录快捷键。`Resources/` 包含设置界面、引导页、图标和背景。`LocalASR/` 含两个转写程序及第三方授权资料。
- `bash build.sh` 默认无需权重。如需构建内嵌模型的 DMG，在核对授权后运行下列命令。它使用 [固定版本的 Paraformer INT8](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/tree/def027084691107096b5ebba69785756d63de6c5) 的 `model.int8.onnx`，校验值见 [model.sha256](LocalASR/Paraformer/model.sha256)。打包过程会挂载、测试和卸载镜像，输出到 `dist/`。此步骤不属于普通源码构建。

```bash
MICWINK_PARAFORMER_MODEL="/path/to/model.int8.onnx" bash package.sh
```

若依赖校验失败，请先确认来源和版本再更换缓存，保留校验步骤。更换权重或构建方式时，建议用全新目录解压，避免混入旧版资源。首次构建后不要直接压缩工作目录对外分发。


## 实验与兼容代码

`VirtualMic/`、`Sources/DoubaoProbe.swift` 和 `Tests/virtual_input.py` 等文件保留了早期虚拟输入实验。常规构建不启用 `MICWINK_EXPERIMENTAL_IME`，也不安装虚拟麦克风。测试构建会编译相关代码，使用模拟状态检验设备不可用和取消路径。旧版听写资料仍可读。历史网页录音界面源码在 `Resources/home.html`、`home.js`、`art.js`，现行主界面由 `Sources/Panel.swift` 绘制。
