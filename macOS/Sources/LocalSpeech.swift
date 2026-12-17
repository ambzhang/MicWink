import Foundation
import CryptoKit

struct SpeechSegment: Decodable { let start: Double, end: Double, text: String }

enum OfflineSpeechModel: String {
    case whisper = "local"
    case paraformer

    var name: String { self == .paraformer ? "Paraformer" : "Whisper" }
    var helper: String { self == .paraformer ? "SujiParaformer" : "SujiASR" }
    var filename: String { self == .paraformer ? "paraformer-zh-int8.onnx" : "ggml-base-q5_1.bin" }
    var byteCount: Int { self == .paraformer ? 243_371_218 : 59_707_625 }
    var sha256: String {
        self == .paraformer ? "f36a0433bcf096bd6d6f11b80a3ac8bed110bdca632fe0d731df8d1a84475945"
                           : "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898"
    }
    var downloadURL: URL {
        switch self {
        case .paraformer:
            return URL(string: "https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/resolve/def027084691107096b5ebba69785756d63de6c5/model.int8.onnx?download=true")!
        case .whisper:
            return URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin")!
        }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let update: @Sendable (Int64) -> Void
    // URLSession serializes delegate callbacks. Limit UI updates during large downloads.
    private var lastUpdate: TimeInterval?
    init(_ update: @escaping @Sendable (Int64) -> Void) { self.update = update }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        if let lastUpdate, now - lastUpdate < 0.15, totalBytesWritten != totalBytesExpectedToWrite { return }
        lastUpdate = now
        update(totalBytesWritten)
    }
}

struct LocalSpeech {
    private static let worker = DispatchQueue(label: "local.micwink.community.offline-asr", qos: .utility)
    let store: Store
    var kind: OfflineSpeechModel = .whisper
    var model: URL { store.root.appendingPathComponent("Models").appendingPathComponent(kind.filename) }
    var runner: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers").appendingPathComponent(kind.helper) }
    private static var paraformerAssets: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Paraformer", isDirectory: true)
    }
    static var bundledParaformer: URL? {
        guard let file = paraformerAssets?.appendingPathComponent(OfflineSpeechModel.paraformer.filename),
              fm.isReadableFile(atPath: file.path),
              (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == OfflineSpeechModel.paraformer.byteCount
        else { return nil }
        return file
    }
    var bundledModel: URL? { kind == .paraformer ? Self.bundledParaformer : nil }
    private var activeModel: URL { bundledModel ?? model }
    var ready: Bool {
        guard fm.isReadableFile(atPath: activeModel.path),
              (try? activeModel.resourceValues(forKeys: [.fileSizeKey]).fileSize) == kind.byteCount,
              fm.isExecutableFile(atPath: runner.path) else { return false }
        if kind == .whisper { return true }
        guard let assets = Self.paraformerAssets else { return false }
        return ["tokens.txt", "silero-vad.onnx"].allSatisfy { fm.isReadableFile(atPath: assets.appendingPathComponent($0).path) }
    }
    // Keep existing Whisper progress directories usable after upgrading.
    var cacheKey: String {
        kind == .whisper ? L("local/zh-Hans/", "local/auto/") + kind.sha256 : "paraformer/silero-v1/" + kind.sha256
    }
    static func mode(_ c: Obj) -> String {
        if c["asrEngine"] as? String == "doubao" { return "paraformer" }
        if let choice = c["asrEngine"] as? String, ["api","local","paraformer"].contains(choice) { return choice }
        if !(c["asrURL"] as? String ?? "").clean.isEmpty { return "api" }
        return bundledParaformer == nil ? "local" : "paraformer"
    }

    func install(_ file: URL) throws {
        let dir = model.deletingLastPathComponent()
        try directory(dir)
        let staging = dir.appendingPathComponent(UUID().uuidString + ".part")
        defer { try? fm.removeItem(at: staging) }
        let failure = Problem(kind.name + L(" 模型校验未通过，请选择完整的 ", " model could not be verified. Select a complete ") + (kind == .paraformer ? "model.int8.onnx" : kind.filename) + "。")
        guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == kind.byteCount else { throw failure }
        try fm.copyItem(at: file, to: staging)
        let input = try FileHandle(forReadingFrom: staging)
        defer { try? input.close() }
        var hash = SHA256()
        while let bytes = try input.read(upToCount: 1 << 20), !bytes.isEmpty { hash.update(data: bytes) }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == kind.sha256 else { throw failure }
        guard rename(staging.path, model.path) == 0 else { throw Problem(L("无法保存模型，请检查磁盘空间和权限。", "Couldn’t save the model. Check disk space and permissions.")) }
    }

    func download(progress: @escaping @Sendable (Int64) -> Void = { _ in }) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(from: kind.downloadURL, delegate: DownloadProgress(progress))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Problem(L("模型下载失败，可重试或导入本地模型。", "Download failed. Retry or import a local model."))
        }
        try install(file)
    }

    func transcribe(_ file: URL, offset: Int) async throws -> String {
        guard ready else { throw Problem(L("请到「模型配置 → 录音转写」下载 ", "Go to Models → Transcription to download ") + kind.name + L("，或设置 API。原录音已保存。", " or configure an API. Your recording is saved.")) }
        var arguments = [activeModel.path, file.path]
        if kind == .whisper {
            arguments.append(L("zh", "auto"))
        } else {
            guard let assets = Self.paraformerAssets else { throw Problem(L("内置转写资源缺失，请重新安装速纪。", "Speech files missing. Reinstall MicWink.")) }
            arguments += ["tokens.txt", "silero-vad.onnx"].map { assets.appendingPathComponent($0).path }
        }
        let binary = runner
        return try await withCheckedThrowingContinuation { continuation in
            Self.worker.async {
                continuation.resume(with: Result { try Self.recognize(binary: binary, arguments: arguments, offset: offset) })
            }
        }
    }

    private static func recognize(binary: URL, arguments: [String], offset: Int) throws -> String {
        let output = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? fm.removeItem(at: output) }
        try Data().write(to: output)
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        if done.wait(timeout: .now() + 1800) == .timedOut {
            process.terminate()
            if done.wait(timeout: .now() + 3) == .timedOut, process.isRunning { kill(process.processIdentifier, SIGKILL) }
            throw Problem(L("本地转写超时，已保留原录音。", "Local transcription timed out. Your recording is safe."))
        }
        guard process.terminationStatus == 0 else { throw Problem(L("本地识别未完成（代码 ", "Local recognition failed (code ") + String(process.terminationStatus) + L("）。请检查模型与录音。", "). Check the model and recording.")) }
        let segments = try JSONDecoder().decode([SpeechSegment].self, from: Data(contentsOf: output))
        return segments.compactMap { segment -> String? in
            let text = (segment.text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? segment.text).clean
            guard !text.isEmpty, segment.start.isFinite, segment.start >= 0, segment.start < 361 else { return nil }
            let time = offset + Int(segment.start)
            return String(format: "[%02d:%02d] ", time / 60, time % 60) + text
        }.joined(separator: "\n")
    }
}
