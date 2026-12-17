# MicWink for macOS · Getting started

[简体中文](使用说明.txt) · [Download](https://github.com/ambzhang/MicWink/releases/latest) · [Build from source](README.en.md)

## Set up once

1. On macOS 13 or later, open the universal DMG and drag **速纪.app** to Applications. If another edition has the same name, keep both in separate locations. This community build uses its own settings and meeting folder. It is ad hoc signed and has not been notarized by Apple.
2. Under **纪要生成方式** (Minutes provider), choose a signed-in **AI 命令行工具** (CLI) or configure an **API** with its endpoint, model ID and key. Click **测试连接** (Test connection), then **保存并开始使用** (Save and start). A CLI sign-in belongs to the selected tool. MicWink does not need an account.
3. The release includes Paraformer for offline Chinese transcription. In **模型配置 → 录音转写** you can also set up Whisper or a speech API. An external speech API receives audio. A CLI or minutes API may transmit transcripts, prompts and edits to its provider. Check the provider before processing sensitive meetings.

## Record or import

- Get the required consent and grant microphone access. Click the microphone or press **Option + R** to start, then click **完成** (Finish) or use the shortcut again. Recording works offline. Change the combination under **快捷键** (Shortcuts).
- In **会议历史** (History), **短录音过滤** moves new recordings shorter than five seconds to the Trash by default. Set the threshold to zero to keep them all. This setting applies to the next recording.
- By default, retained meetings enter processing five seconds after recording ends. Allow notifications to jump to completed minutes. You can turn off automatic processing and start it manually from History.
- Use **导入音视频** (Import media) or **Command + O** to process a local audio or video file. Import starts processing directly.

## Review, correct and export

Select a meeting in **会议历史** to replay it, show the recording in Finder or switch between **逐字稿** (Transcript) and **会议纪要** (Minutes). Under **提示词配置** you can change the default instructions. **本场纪要提示词** overrides them for one meeting.

Select **编辑纪要** (Edit minutes) to correct a name or term. Choose **仅保存** to save locally, or **保存并重新生成** to save first and ask the model to revise related passages. This may send the minutes and relevant changes to your provider. **撤销重新生成** restores your manually edited version. The original recording and transcript are preserved. Export to HTML, PDF or Markdown.

## Local files

Each meeting has its own folder in `~/Library/Application Support/MicWink Community/Meetings/`. Recordings use about 115 MB per hour. MicWink does not add encryption to the audio files. Deleting a meeting moves it to the Trash. To restore it, put it back in Finder and refresh History.
