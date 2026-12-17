# MicWink for macOS · Getting started

[简体中文](使用说明.txt) · [Download](https://github.com/ambzhang/MicWink/releases/latest) · [Build from source](README.en.md)

## Choose a language

On Chinese systems, MicWink starts in Simplified Chinese. On other systems, it starts in English. To change this, use the application menu → **Language / 语言**. Quit MicWink and reopen the app to apply the change. The default minutes prompt follows the interface language. Saved meetings and custom prompts keep their original text.

## Set up once

1. On macOS 13 or later, open the universal DMG and drag **速纪.app** to Applications. If another edition has the same name, keep both in separate locations. This community build uses its own settings and meeting folder. It is ad hoc signed and has not been notarized by Apple.
2. Under **Generate minutes with**, choose a signed-in **AI command-line tool** (CLI) or configure an **API key** with its endpoint, model ID and key. Click **Test connection**, then **Save & start**. A CLI sign-in belongs to the selected tool. MicWink does not need an account.
3. The release includes Paraformer for offline Chinese transcription. In **Models → Transcription** you can also set up Whisper or a speech API. An external speech API receives audio. A CLI or minutes API may transmit transcripts, prompts and edits to its provider. Check the provider before processing sensitive meetings.

## Record or import

- Get the required consent and grant microphone access. Click the microphone or press **Option + R** to start, then click **Finish** or use the shortcut again. Recording works offline. Change the combination under **Shortcuts**.
- In **History**, **Short recordings** moves new recordings shorter than five seconds to the Trash by default. Set the threshold to zero to keep them all. This setting applies to the next recording.
- By default, retained meetings enter processing five seconds after recording ends. Allow notifications to jump to completed minutes. You can turn off automatic processing and start it manually from History.
- Use **Import media** or **Command + O** to process a local audio or video file. Import starts processing directly.

## Review, correct and export

Select a meeting in **History** to replay it, show the recording in Finder or switch between **Transcript** and **Minutes**. Under **Prompts** you can change the default instructions. **Prompt for this meeting** overrides them for one meeting.

Select **Edit minutes** to correct a name or term. Choose **Save only** to save locally, or **Save & regenerate** to save first and ask the model to revise related passages. This may send the minutes and relevant changes to your provider. **Undo regeneration** restores your manually edited version. The original recording and transcript are preserved. Export to HTML, PDF or Markdown.

## Local files

Each meeting has its own folder in `~/Library/Application Support/MicWink Community/Meetings/`. Recordings use about 115 MB per hour. MicWink does not add encryption to the audio files. Deleting a meeting moves it to the Trash. To restore it, put it back in Finder and refresh History.
