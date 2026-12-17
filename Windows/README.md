# 速纪 Windows · 0.1.1

**简体中文** · [English](README.en.md) · [使用说明](使用说明.txt) · [项目首页](../README.md)

原生 WPF 客户端。`Core` 负责会议存储、Paraformer 本地识别、纪要生成和导出。`Desktop` 提供 WASAPI 录音、全局快捷键、托盘和登录启动。`Smoke` 用合成语音和本机模拟接口检查核心功能。

## 构建和运行

在 Windows 安装 [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) 和 PowerShell 7。以下命令均在仓库的 `Windows` 子目录运行。

```powershell
./Prepare-Models.ps1
dotnet run --project Desktop
```

默认从上游获取 Paraformer 中文 INT8、词表和 Silero VAD，按 SHA-256 校验后放入 `Models`。已有正确文件会直接复用，校验失败会中止，原文件会保留。初次还原 .NET 依赖需要连接 NuGet。模型文件的来源和许可见[依赖说明](../THIRD_PARTY.md)。

如已有下列文件，把它们放在同一个目录，用 `-Source` 指向该目录。加上 `-Offline` 后脚本不会下载缺少的模型文件。

- `paraformer-zh-int8.onnx` 或 `model.int8.onnx`
- `tokens.txt`
- `silero-vad.onnx`

```powershell
./Prepare-Models.ps1 -Source 'D:\Models\Paraformer' -Offline
```

## 生成分发包

```powershell
./Publish.ps1
```

脚本默认发布自包含的 win-x64 ZIP，输出在 `dist` 下。用 `-Model` 可另行指定同版本的识别权重路径。已有同名包时请改用其他 `-Output` 目录。解压后运行 `MicWink.exe`，保留其余文件。打包前请自行核对所附模型及依赖的再分发条款。

## 核心测试

准备一段 16 kHz、16 位单声道 PCM WAV 中文合成音，包含「测试」，放到 `Smoke/probe.wav`，勿使用私人录音。也可以复用 Mac 版构建生成的 `macOS/Resources/probe.wav`。在模型准备完成后执行以下命令。

```powershell
dotnet run --project Smoke -- "$PWD/Models"
```

测试覆盖设置持久化、离线转写、模拟 HTTP 请求、修改联动、HTML 转义等。实际麦克风、快捷键和托盘行为需要在 Windows 桌面验证。参见[使用说明](使用说明.txt)。
