# MicWink for Windows · Getting started

[简体中文](使用说明.txt) · [Download](https://github.com/ambzhang/MicWink/releases/latest) · [Build from source](README.en.md)

## Choose a language

On Chinese systems, MicWink starts in Simplified Chinese. On other systems, it starts in English. To change this, use **Models → Language / 语言** on the setup or settings page. Choose **Quit MicWink** from the system tray and reopen the app to apply the change. The default minutes prompt follows the interface language. Saved meetings and custom prompts keep their original text.

## First recording

1. Extract the entire x64 ZIP to a permanent folder. Keep the models, libraries and assets beside the executable. Start **速纪/MicWink.exe**.
2. Select **AI command-line tool** to use a CLI you have signed in to, or **API key** to enter a Chat Completions endpoint, model ID and API key. Test the connection and save. This configures how MicWink writes minutes.
3. Press **Alt + R** to record and press it again to stop. Under **Shortcuts** you can change the combination and start the tray app at sign-in. Close the window to leave the shortcut active. To quit, right-click the tray icon and choose **Quit MicWink**.
4. The release includes Paraformer. Recording and Chinese speech recognition work offline. A CLI or API may send the transcript to a provider. Check its data handling before recording a sensitive conversation.

## Review and export

Open **History** to replay the audio and read the transcript. Select **Minutes → Edit minutes** to correct a name, term or fact. **Save only** saves locally without invoking the model. **Save & regenerate** saves your edits and asks the model to apply related changes across the minutes. An online service receives the minutes and relevant before-and-after text. **Undo regeneration** restores the manually edited version. The original audio and transcript stay intact.

Export as HTML or Markdown. **Preview / Print PDF** opens the minutes in a browser. Choose **Save as PDF** in its print dialog.

Your settings and recordings are under `%LOCALAPPDATA%\MicWink`. Meetings removed from history can be recovered from the `Deleted` subfolder.
