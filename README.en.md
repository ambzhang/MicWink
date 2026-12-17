<div align="center">
  <img src="macOS/Resources/settings.brand.png" width="92" alt="MicWink microphone">
  <h1>MicWink · 速纪</h1>
  <p>Start with a shortcut. Transcribe offline. Get editable minutes after the meeting.</p>
  <p><a href="README.md">简体中文</a> · <b>English</b></p>
  <p><a href="https://github.com/ambzhang/MicWink/releases/latest"><b>Download desktop builds</b></a> · <a href="macOS/README.en.md">macOS build guide</a> · <a href="Windows/README.en.md">Windows build guide</a> · <a href="LICENSE">Apache 2.0</a></p>
</div>

## Why MicWink

- **Start recording right away.** With the shortcut helper or tray app running, press `Option + R` on Mac or `Alt + R` on Windows from any app. Press again to finish. Speech models only load for transcription, so recording can start without waiting for them.
- **Transcribe offline.** Both desktop builds include Paraformer. Turn Chinese speech into text on your computer with no extra model download or per-minute transcription fees.
- **Automate the follow-up.** By default, MicWink filters out accidental recordings under five seconds and starts processing retained recordings five seconds after you stop. Review the audio, transcript and minutes together in History.
- **Use your own AI.** Choose a signed-in CLI or your own API and customize the prompt. No MicWink account is required. Online providers receive your transcript.
- **Correct a term once.** Fix a name or term and choose **Save and regenerate** to update related passages. Undo the rewrite to return to your manual edits. The recording and transcript stay intact.

## Install

| Platform | Download and run | Start / stop |
| --- | --- | --- |
| macOS 13 or later · Apple silicon and Intel | [Universal DMG](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/MicWink-0.1.47-macOS-universal.dmg) · Open the disk image and drag 速纪.app to Applications. | Option + R |
| Windows x64 · Preview | [Self-contained ZIP](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/MicWink-0.1.2-Windows-x64.zip) · Extract the whole archive, then run MicWink.exe in the 速纪 folder. | Alt + R |

**English and Simplified Chinese.** MicWink follows your system language, using English on non-Chinese systems. To switch, choose **Language / 语言** in the Mac app menu or under **Models** on Windows, then quit and reopen the app. The built-in minutes prompt follows your choice. Existing meetings and custom prompts keep their original text.

Both builds include Paraformer for offline **Chinese** speech recognition. See the [Mac guide](macOS/USER_GUIDE.en.md) or [Windows guide](Windows/USER_GUIDE.en.md) for setup.

The Mac build uses an ad hoc signature and has not been notarized by Apple. The Windows executable is unsigned. Compare your download with the [SHA-256 checksums](https://github.com/ambzhang/MicWink/releases/download/desktop-2026.12.17-bilingual/SHA256SUMS.txt).

## Screenshots

Captured in the macOS app with a fictional meeting about a spring market. Select an image to view it at full resolution.

<p align="center">
  <img src="docs/screenshots/en/recorder.png" width="42%" alt="One-click recorder">
  &nbsp;&nbsp;
  <img src="docs/screenshots/en/recording.png" width="42%" alt="Waveform and timer during recording">
</p>

![Minutes with an overview, timed outline and export options](docs/screenshots/en/minutes.png)

<details>
<summary>Show meeting history and individual topics</summary>

![Meeting history and media import](docs/screenshots/en/history.png)

![Notes grouped by topic and time](docs/screenshots/en/topic.png)

</details>

## Compare desktop features

On first launch, choose a minutes provider, test the connection and save. On Mac you can also import existing audio and video files. Export your minutes as HTML, Markdown or PDF.

| Feature | macOS 0.1.47 | Windows 0.1.2 preview |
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
