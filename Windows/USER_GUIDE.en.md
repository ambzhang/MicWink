# MicWink for Windows · Getting started

[简体中文](使用说明.txt) · [Download](https://github.com/ambzhang/MicWink/releases/latest) · [Build from source](README.en.md)

## First recording

1. Extract the entire x64 ZIP to a permanent folder. Keep the models, libraries and assets beside the executable. Start **速纪/MicWink.exe**.
2. Select **AI 命令行工具** to use a CLI you have signed in to, or **API** to enter a Chat Completions endpoint, model ID and API key. Test the connection and save. This configures how MicWink writes minutes.
3. Press **Alt + R** to record and press it again to stop. Under **快捷键** (Shortcuts) you can change the combination and start the tray app at sign-in. Close the window to leave the shortcut active. To quit, right-click the tray icon and choose **退出速纪**.
4. The release includes Paraformer. Recording and Chinese speech recognition work offline. A CLI or API may send the transcript to a provider. Check its data handling before recording a sensitive conversation.

## Review and export

Open **会议历史** (History) to replay the audio and read the transcript. Select **会议纪要 → 编辑纪要** to correct a name, term or fact. **仅保存** saves locally without invoking the model. **保存并重新生成** saves your edits and asks the model to apply related changes across the minutes. An online service receives the minutes and relevant before-and-after text. **撤销重新生成** restores the manually edited version. The original audio and transcript stay intact.

Export as HTML or Markdown. **预览 / 打印 PDF** opens the minutes in a browser. Choose **Save as PDF** in its print dialog.

Your settings and recordings are under `%LOCALAPPDATA%\MicWink`. Meetings removed from history can be recovered from the `Deleted` subfolder.
