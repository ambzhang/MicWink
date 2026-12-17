import AppKit
import UniformTypeIdentifiers
import WebKit
import AVFoundation
import Foundation

/// Decode into the same format as microphone recordings. Publish only a complete meeting.
enum MediaImport {
    static func save(_ url: URL, in store: Store, progress: @Sendable (Int) -> Void) async throws -> String {
        try Task.checkCancellation()
        guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw Problem(L("请选择本机可读取的音频或视频文件。", "Choose a readable local audio or video file."))
        }
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        let tracks: [AVAssetTrack]
        let video: Bool
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
            video = try await !asset.loadTracks(withMediaType: .video).isEmpty
        } catch {
            throw Problem(L("无法打开这个文件，请确认文件完整，或转换为 M4A、WAV、MP4 后重试。", "Couldn’t open the file. Check it or convert it to M4A, WAV or MP4."))
        }
        guard !tracks.isEmpty else { throw Problem(L("文件里没有音轨，请选择带声音的视频或音频文件。", "No audio track found. Choose media with sound.")) }
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        try Task.checkCancellation()
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: store.meetings, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let id = UUID().uuidString
        let folder = scratch.appendingPathComponent(id, isDirectory: true)
        try directory(folder)
        let file = folder.appendingPathComponent("recording.caf")
        let frames = try extract(asset, tracks: tracks, seconds: seconds, to: file, progress: progress)
        try Task.checkCancellation()
        let audio = try AVAudioFile(forReading: file)
        guard frames > 0, audio.length == frames, audio.fileFormat.sampleRate == 16000,
              audio.fileFormat.channelCount == 1 else { throw Problem(L("没有读到完整音频，请检查文件后重试。", "Incomplete audio. Check the file and try again.")) }
        let title = url.deletingPathExtension().lastPathComponent.components(separatedBy: .newlines).joined(separator: " ").clean
        let meta: Obj = ["id": id, "title": title.isEmpty ? L("导入的会议", "Imported meeting") : title,
                         "time": Date().timeIntervalSince1970, "duration": Double(frames) / 16000,
                         "status": "待转写", "importedName": url.lastPathComponent, "mediaKind": video ? "video" : "audio"]
        try writeObj(meta, folder.appendingPathComponent("meeting.json"))
        try Task.checkCancellation()
        try fm.moveItem(at: folder, to: store.folder(id))
        return id
    }

    private static func extract(_ asset: AVAsset, tracks: [AVAssetTrack], seconds: Double, to url: URL,
                                progress: @Sendable (Int) -> Void) throws -> Int64 {
        let reader = try AVAssetReader(asset: asset)
        let settings: Obj = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                             AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                             AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
        output.alwaysCopiesSampleData = false
        let unsupported = Problem(L("无法解码音轨，请使用未加密的文件，或转换为 WAV、M4A 后重试。", "Couldn’t decode this track. Try an unencrypted file, WAV or M4A."))
        guard reader.canAdd(output) else { throw unsupported }
        reader.add(output)
        guard reader.startReading() else { throw unsupported }
        defer { if reader.status == .reading { reader.cancelReading() } }
        let sink = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: sink.processingFormat, frameCapacity: 8192) else {
            throw Problem(L("无法创建音频缓冲区。", "Couldn’t create an audio buffer."))
        }
        var total: Int64 = 0
        var sent = 0
        while try autoreleasepool(invoking: { () throws -> Bool in
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { return false }
            let count = CMSampleBufferGetNumSamples(sample)
            guard count > 0 else { return true }
            guard let format = CMSampleBufferGetFormatDescription(sample),
                  let pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
                  pcm.mFormatID == kAudioFormatLinearPCM, pcm.mSampleRate == 16000,
                  pcm.mChannelsPerFrame == 1, pcm.mBytesPerFrame == 2 else { throw unsupported }
            var offset = 0
            while offset < count {
                let length = min(count - offset, Int(buffer.frameCapacity))
                buffer.frameLength = AVAudioFrameCount(length)
                guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: Int32(offset),
                      frameCount: Int32(length), into: buffer.mutableAudioBufferList) == noErr else { throw unsupported }
                try sink.write(from: buffer)
                offset += length
                total += Int64(length)
            }
            return true
        }) {
            if seconds.isFinite, seconds > 0 {
                let percent = Int(min(99, Double(total) / 16000 / seconds * 100))
                if percent > sent { sent = percent; progress(percent) }
            }
        }
        try Task.checkCancellation()
        guard reader.status == .completed else { throw unsupported }
        return total
    }
}

extension Desktop {
    @objc func importFromMenu() {
        guard !requiresModelSetup else { showSettings(); return }
        if !mainWindow.isVisible || mainWindow.isMiniaturized { showSettings() }
        Task { @MainActor in
            do {
                let id = try await chooseMedia()
                if !id.isEmpty, mainWindow.isVisible { openNotifiedMinutes(id) }
            } catch { warn(error.localizedDescription) }
        }
    }

    func chooseMedia() async throws -> String {
        guard mediaTask == nil else { throw Problem(L("正在提取音频，请等当前文件导入完成。", "Wait for the current import to finish.")) }
        guard let parent = mainWindow, parent.attachedSheet == nil else { return "" }
        let panel = NSOpenPanel()
        panel.title = L("导入音视频", "Import media")
        panel.prompt = L("导入并生成纪要", "Import & summarize")
        panel.allowedContentTypes = [.audio, .movie]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.appearance = parent.effectiveAppearance
        let online = offlineSpeech(try store.config()) == nil
        panel.message = L("速纪会在本机提取并保存音频，原文件保持不变。", "MicWink extracts audio locally and leaves the original unchanged. ") +
            (online ? L("音频将发送到已配置的转写服务。", "Audio will go to your speech provider. ") : L("音频将在本机转写。", "Transcription runs on this Mac. ")) +
            L("逐字稿将交给当前纪要模型处理。", "Your minutes model will receive the transcript.")
        let choice: URL? = await withCheckedContinuation { reply in
            panel.beginSheetModal(for: parent) { result in reply.resume(returning: result == .OK ? panel.url : nil) }
        }
        guard let url = choice else { return "" }
        if settingsWindow == nil { showSettings() }
        do { return try await importMedia(url) }
        catch is CancellationError { return "" }
    }

    private func publishImport(_ state: Obj) {
        mediaStatus = state
        settings?.callAsyncJavaScript("window.showMediaImport?.(state)", arguments: ["state":state],
                                      in: nil, in: .page, completionHandler: nil)
    }

    func importMedia(_ url: URL) async throws -> String {
        guard !requiresModelSetup else { throw Problem(L("请先完成纪要模型配置。", "Set up your minutes model first.")) }
        guard mediaTask == nil else { throw Problem(L("正在提取音频，请等当前文件导入完成。", "Wait for the current import to finish.")) }
        let library: Store = store
        let token = UUID().uuidString
        let report: @MainActor @Sendable (Int) -> Void = { [weak self] percent in
            guard let self, percent == 0 || self.mediaStatus["token"] as? String == token else { return }
            self.publishImport(["name":url.lastPathComponent, "percent":percent, "token":token])
        }
        let task = Task.detached(priority: .utility) {
            try await MediaImport.save(url, in: library) { percent in
                Task { @MainActor in report(percent) }
            }
        }
        mediaTask = task
        report(0)
        defer { mediaTask = nil; publishImport([:]) }
        let id: String
        do { id = try await task.value }
        catch {
            if task.isCancelled { throw CancellationError() }
            throw error
        }
        // Explicit imports run immediately, independently of the microphone timer and short-recording filter.
        Task { @MainActor in
            do { try await self.process(id, automatic: true) }
            catch {
                if !self.jobs.contains(id), let meta = try? self.store.meta(id), (meta["error"] as? String ?? "").isEmpty {
                    try? self.store.set(id, ["error":error.localizedDescription])
                }
            }
            self.notify()
        }
        return id
    }
}
