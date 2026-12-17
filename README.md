<div align="center">
  <img src="macOS/Resources/settings.brand.png" width="92" alt="速纪麦克风图标">
  <h1>速纪 · MicWink</h1>
  <p>一键录音，在本机转写，用自己选择的模型整理会议纪要。</p>
  <p><a href="macOS/README.md">macOS 构建</a> · <a href="Windows/README.md">Windows 构建</a> · <a href="#数据会去哪里">数据流向</a> · <a href="LICENSE">Apache 2.0</a></p>
</div>

MicWink is a native meeting recorder for macOS and Windows. Record offline, transcribe locally and generate editable meeting minutes with a CLI or API of your choice.

## 从录音到纪要

1. 首次启动时选择 AI 命令行工具或 API，测试纪要模型并保存。按需配置本地转写模型。
2. 点击麦克风或按全局快捷键开始录音，再按一次结束。录音无需联网，默认过滤不足 5 秒的误触录音。
3. 在会议历史里回听原声、查看逐字稿和纪要。自动整理可关闭，保留的会议也可以手动处理。
4. 人工修正术语或人名后，选择「保存并重新生成」让模型更新相关段落。确认内容后导出 HTML、Markdown 或 PDF。

| 平台 | macOS | Windows |
| --- | --- | --- |
| 源码 | [macOS/](macOS/) · 0.1.46 | [Windows/](Windows/) · 0.1.1 预览版 |
| 界面 | Swift、AppKit 和 WebKit | C#、.NET 10 和 WPF |
| 构建目标 | macOS 13+，Intel 和 Apple 芯片 | 默认 Windows x64 |
| 录音快捷键 | ⌥ R | Alt + R |
| 语音转写 | Paraformer、Whisper 或自选 API | Paraformer |
| 纪要模型 | CLI 或 API | CLI 或 API |
| PDF | 应用内导出 | 浏览器打印为 PDF |
| 使用说明 | [Mac 版](macOS/使用说明.txt) | [Windows 版](Windows/使用说明.txt) |

Mac 版还可以直接导入本地音视频。两个客户端独立运行，分别保存各自的设置和会议。

## 从源码运行

先克隆项目。

```sh
git clone https://github.com/ambzhang/MicWink.git
cd MicWink
```

### macOS

准备 Xcode 或 Command Line Tools、Python 3 和中文系统语音。在仓库根目录执行以下命令。

```sh
cd macOS
bash build.sh
open ./速纪.app
```

首次构建获取校验过的依赖，输出本地签名的通用应用。默认构建不附带识别权重，在「模型配置 → 录音转写」下载或导入即可。[构建、离线缓存和测试](macOS/README.md)

### Windows

准备 .NET 10 SDK 和 PowerShell 7。在仓库根目录执行以下命令。第一步脚本会下载并校验 Paraformer 权重、词表和语音活动检测模型。

```powershell
cd Windows
./Prepare-Models.ps1
dotnet run --project Desktop
```

要生成自包含 ZIP，执行 `./Publish.ps1`。已有模型时可指定本地目录离线校验，具体见 [Windows 构建和测试](Windows/README.md)。

## 数据会去哪里

- 录音、逐字稿和纪要默认保存在本机。请在录音前告知参会者并取得所需同意，注意设备权限和备份。
- 选择本地转写时，语音识别在电脑上运行。Mac 版若配置外部语音 API，会把音频提交给所选服务。
- 纪要模型与转写模型分开配置。所选 CLI 或 API 会收到逐字稿、提示词或编辑内容。即使 CLI 在本机启动，它也可能使用云端服务。需要全程离线时，请选择已准备好的本地模型并核实它的网络行为。
- 请勿在公开 Issue、日志或代码中粘贴密钥、真实录音、会议内容或个人路径。反馈问题时可使用合成样本和脱敏的复现步骤。

## 许可与贡献

本仓库的原创代码使用 [Apache License 2.0](LICENSE)。模型权重、第三方运行库和安装包不在仓库中。第三方组件及模型按各自的许可和使用条件获取，见 [依赖与来源](THIRD_PARTY.md)。

欢迎提交修复或构建改进。请说明修改的平台、系统版本、复现步骤和已运行的测试。
