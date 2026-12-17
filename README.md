<div align="center">
  <img src="macOS/Resources/settings.brand.png" width="92" alt="速纪麦克风图标">
  <h1>速纪 · MicWink</h1>
  <p>一键开录，离线转写，散会后自动整理出可编辑的纪要。</p>
  <p><b>简体中文</b> · <a href="README.en.md">English</a></p>
  <p><a href="https://github.com/ambzhang/MicWink/releases/latest"><b>下载桌面版</b></a> · <a href="macOS/README.md">macOS 构建</a> · <a href="Windows/README.md">Windows 构建</a> · <a href="#数据会去哪里">数据流向</a> · <a href="LICENSE">Apache 2.0</a></p>
</div>

## 为什么用速纪

- **启动快，按一下就录。** 快捷键助手或托盘运行时，在任意窗口按下 Mac 的 `⌥ R` 或 Windows 的 `Alt + R` 即可开始，再按一次结束。转写模型用到时才加载，开录不用等模型。
- **断网也能转写。** 两端发布包都内置 Paraformer，中文录音在本机转成逐字稿，无需额外下载模型，也无需按分钟支付转写费。
- **散会后自动整理。** 默认过滤不足 5 秒的误触录音。保留的录音在结束 5 秒后开始处理，回到会议历史就能回听原声、核对逐字稿和纪要。
- **沿用自己的 AI 工具。** 选择已登录的命令行工具或自己的 API，按需调整提示词。无需注册速纪账号。使用在线模型时，逐字稿会发送给所选服务。
- **改一处，同步修正相关段落。** 改对人名或术语后，选「保存并重新生成」，让模型检查整篇纪要。结果不合适，可以撤回到手动修改后的版本，原录音和逐字稿保留。

## 下载安装

| 平台 | 安装方式 | 开始 / 结束录音 |
| --- | --- | --- |
| macOS 13 及以上 · Apple 芯片和 Intel | [下载通用版 DMG](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/MicWink-0.1.47-macOS-universal.dmg)，打开后将「速纪.app」拖入「应用程序」。 | ⌥ R |
| Windows x64 · 预览版 | [下载自包含 ZIP](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/MicWink-0.1.2-Windows-x64.zip)，完整解压后运行「速纪」目录下的 MicWink.exe。 | Alt + R |

**界面支持简体中文和英文。** 默认跟随系统，中文系统显示简体中文，其他系统显示英文。Mac 在应用菜单的「界面语言 / Language」中切换，Windows 在「模型配置 → Language / 语言」中切换，退出并重新打开后生效。内置纪要提示词随界面切换，已有会议和自定义提示词保留原文。

两个发布包均内置 Paraformer 中文离线转写模型。Mac 版使用本机临时签名，未经 Apple 公证。Windows 版未签名。下载后可核对 [SHA-256 校验值](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/SHA256SUMS.txt)。

## 界面预览

macOS 实机界面，使用虚构的「春日市集筹备会」演示。 点击图片可查看原图。

<p align="center">
  <img src="docs/screenshots/recorder.png" width="42%" alt="一键开始录音">
  &nbsp;&nbsp;
  <img src="docs/screenshots/recording.png" width="42%" alt="录音中的声波与计时">
</p>

![会议概览、时间大纲和导出选项](docs/screenshots/minutes.png)

<details>
<summary>展开查看会议历史和分议题纪要</summary>

![会议历史与音视频导入](docs/screenshots/history.png)

![按议题整理的内容和行动项](docs/screenshots/topic.png)

</details>

## 两端功能对照

首次启动时选择纪要模型，测试连接并保存。Mac 版还可以导入已有音视频。整理完成后可导出 HTML、Markdown 或 PDF。

| 平台 | macOS | Windows |
| --- | --- | --- |
| 源码 | [macOS/](macOS/) · 0.1.47 | [Windows/](Windows/) · 0.1.2 预览版 |
| 界面 | Swift、AppKit 和 WebKit | C#、.NET 10 和 WPF |
| 构建目标 | macOS 13+，Intel 和 Apple 芯片 | 默认 Windows x64 |
| 录音快捷键 | ⌥ R | Alt + R |
| 语音转写 | Paraformer、Whisper 或自选 API | Paraformer |
| 纪要模型 | CLI 或 API | CLI 或 API |
| PDF | 应用内导出 | 浏览器打印为 PDF |
| 使用说明 | [Mac 版](macOS/使用说明.txt) | [Windows 版](Windows/使用说明.txt) |

两个客户端独立运行，分别保存各自的设置和会议。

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

本仓库的原创代码使用 [Apache License 2.0](LICENSE)。模型权重和第三方运行库随发布包提供，未提交到 Git 源码树。第三方组件及模型按各自的许可和使用条件获取，见 [依赖与来源](THIRD_PARTY.md)。

欢迎提交修复或构建改进。请说明修改的平台、系统版本、复现步骤和已运行的测试。
