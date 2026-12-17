# MicWink for Windows · 0.1.1 preview

[简体中文](README.md) · **English** · [User guide](USER_GUIDE.en.md) · [Project home](../README.en.md)

The WPF client uses `Core` for local storage, Paraformer recognition, minutes and export. `Desktop` provides WASAPI recording, shortcuts, a tray icon and optional startup at login. `Smoke` tests core behavior using synthetic speech and a local mock service.

## Build and run

Install the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) and PowerShell 7. Run from the `Windows` directory.

```powershell
./Prepare-Models.ps1
dotnet run --project Desktop
```

The preparation script verifies SHA-256 digests and stores model assets under `Models`. It reuses existing valid files and leaves mismatches untouched. The first .NET restore needs NuGet access. See [third-party notices](../THIRD_PARTY.en.md).

For offline model setup, put all three assets in one folder. Use `-Offline` to prevent the script from downloading missing model files.

- `paraformer-zh-int8.onnx` or `model.int8.onnx`
- `tokens.txt`
- `silero-vad.onnx`

```powershell
./Prepare-Models.ps1 -Source 'D:\Models\Paraformer' -Offline
```

## Package

```powershell
./Publish.ps1
```

This creates a self-contained win-x64 ZIP under `dist`. Set `-Model` to use another local copy of the same model revision or `-Output` to avoid overwriting an existing archive. Retain the folder hierarchy and review the redistribution terms of all included assets.

## Test the core

Supply a synthetic 16 kHz mono 16-bit PCM WAV containing the word “测试” at `Smoke/probe.wav`. You can reuse the Mac test sample. Do not use private recordings. Once model files are available, run the following command.

```powershell
dotnet run --project Smoke -- "$PWD/Models"
```

This checks local transcription, saved settings, meeting history, mock HTTP calls, linked corrections and HTML escaping. Microphone, tray and shortcut behavior must be tested on Windows.
