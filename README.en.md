<div align="center">
  <img src="macOS/Resources/settings.brand.png" width="92" alt="MicWink microphone">
  <h1>MicWink · 速纪</h1>
  <p>Record with a shortcut. Transcribe locally. Turn a transcript into editable minutes using your own AI provider.</p>
  <p><a href="README.md">简体中文</a> · <b>English</b></p>
  <p><a href="https://github.com/ambzhang/MicWink/releases/latest"><b>Download desktop builds</b></a> · <a href="macOS/README.en.md">macOS build guide</a> · <a href="Windows/README.en.md">Windows build guide</a> · <a href="LICENSE">Apache 2.0</a></p>
</div>

## Install

| Platform | Download and run | Start / stop |
| --- | --- | --- |
| macOS 13 or later · Apple silicon and Intel | [Universal DMG](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17/MicWink-0.1.46-macOS-universal.dmg) · Open the disk image and drag 速纪.app to Applications. | Option + R |
| Windows x64 · Preview | [Self-contained ZIP](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17/MicWink-0.1.1-Windows-x64.zip) · Extract the whole archive, then run MicWink.exe in the 速纪 folder. | Alt + R |

These desktop builds include Paraformer for offline Chinese speech recognition. The interface is in Simplified Chinese. The [Mac guide](macOS/USER_GUIDE.en.md) and [Windows guide](Windows/USER_GUIDE.en.md) map the main controls to English. The Mac build uses an ad hoc signature and has not been notarized by Apple. The Windows executable is unsigned. Compare your download with the [SHA-256 checksums](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17/SHA256SUMS.txt).

## Screenshots

Captured in the macOS app with a fictional meeting about a spring market. Select an image to view it at full resolution.

<p align="center">
  <img src="docs/screenshots/recorder.png" width="42%" alt="One-click recorder">
  &nbsp;&nbsp;
  <img src="docs/screenshots/recording.png" width="42%" alt="Waveform and timer during recording">
</p>

![Minutes with an overview, timed outline and export options](docs/screenshots/minutes.png)

<details>
<summary>Show meeting history and individual topics</summary>

![Meeting history and media import](docs/screenshots/history.png)

![Notes grouped by topic and time](docs/screenshots/topic.png)

</details>

## From recording to minutes

1. On first launch, choose a CLI or API for generating minutes, test the connection and save. This step is separate from speech recognition.
2. Click the microphone or press your shortcut to start. Press again to finish. Recording works offline. By default, recordings shorter than five seconds are discarded.
3. Open meeting history to replay audio, review a transcript and check the minutes. Automatic processing is optional. On Mac, you can also import a local audio or video file.
4. Edit a name or term, then choose **Save and regenerate** to apply related corrections. Review the changes before exporting the minutes.

| Feature | macOS 0.1.46 | Windows 0.1.1 preview |
| --- | --- | --- |
| Native client | [Swift, AppKit and WebKit](macOS/) | [C#, .NET 10 and WPF](Windows/) |
| Transcription | Paraformer, Whisper or a speech API | Paraformer |
| Minutes | CLI or API | CLI or API |
| Export | HTML, Markdown and PDF | HTML, Markdown and Print to PDF |

## Build from source

```sh
git clone https://github.com/ambzhang/MicWink.git
cd MicWink
```

### macOS

Install Xcode or Command Line Tools, Python 3 and a Chinese system voice. From the repository root, run the following commands.

```sh
cd macOS
bash build.sh
open ./速纪.app
```

The default source build does not include recognition weights. Download or import them in settings. See the [macOS guide](macOS/README.en.md) for offline builds and tests.

### Windows

Install the .NET 10 SDK and PowerShell 7. From the repository root, run the following commands.

```powershell
cd Windows
./Prepare-Models.ps1
dotnet run --project Desktop
```

The first script obtains the Chinese Paraformer model, vocabulary and voice activity detector. To create a self-contained ZIP, run `./Publish.ps1`. For offline model setup and tests, see the [Windows guide](Windows/README.en.md).

## Where does the data go?

- Each client keeps its own recordings, transcripts and minutes on the device. Obtain any necessary consent before recording. Protect your device and backups.
- Local transcription processes speech on your computer. Choosing a remote speech API on Mac sends the audio to that service.
- The configured CLI or API receives text for generating and revising minutes. A CLI running on your computer may still use cloud services. Verify its network behavior before using it with confidential meetings.
- Keep credentials, recordings, meeting content and personal paths out of public issues, logs and commits. Use synthetic examples when reporting problems.

## Licensing and contributions

Original code is available under the [Apache License 2.0](LICENSE). Model weights, third-party runtimes and installers are kept out of the Git source tree. See [third-party notices](THIRD_PARTY.en.md) for sources and terms. When submitting a fix, include the platform, OS version, reproduction steps and tests you ran.
