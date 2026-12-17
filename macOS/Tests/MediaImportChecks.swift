import AVFoundation
import Foundation

extension Checks {
    // Both tiny H.264 fixtures use solid colour frames. Only meeting.mp4 includes
    // the synthetic probe.wav phrase, encoded as 48 kHz stereo AAC.
    @MainActor static func waitForImport(_ id: String, _ app: Desktop) async throws -> Obj {
        for _ in 0..<1200 {
            let record = try app.store.meta(id)
            if !app.jobs.contains(id), record["status"] as? String == "纪要已生成" {
                return try app.reportDetail(id)
            }
            if let reason = record["error"] as? String, !reason.isEmpty { throw Problem(reason) }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw Problem("导入未生成纪要")
    }

    @MainActor static func checkMediaImport(_ tmp: URL, _ cfg: Obj, _ source: URL) async throws {
        let app = Desktop()
        let root = tmp.appendingPathComponent("media-import")
        let store = try Store(root)
        app.store = store
        app.vault = FixtureVault()
        app.requestMic = { fatalError("导入文件不应申请麦克风权限") }
        try app.save(cfg)
        _ = try await app.action("setAutoMinutes", ["enabled": false])
        let resources = Bundle.main.resourceURL!
        let bad = root.appendingPathComponent("损坏.mp4")
        try Data("invalid".utf8).write(to: bad)
        for file in [bad, resources.appendingPathComponent("no-audio.mp4")] {
            do {
                _ = try await app.importMedia(file)
                throw Problem("错误地导入了无效文件")
            } catch {
                try expect(!error.localizedDescription.contains("错误地导入"), "拒绝无效文件")
                if file != bad { try expect(error.localizedDescription.contains("没有音轨"), "无音轨说明") }
            }
            try expect(store.list().isEmpty && app.mediaTask == nil && app.mediaStatus.isEmpty, "失败后无空会议")
        }
        let cancelled = Task {
            try await MediaImport.save(source, in: store) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        do { _ = try await cancelled.value; throw Problem("取消导入后仍然存档") }
        catch is CancellationError {}
        try expect(store.list().isEmpty, "取消后无残留")
        let probe = try AVAudioFile(forReading:source)
        let expected = Double(probe.length) / probe.fileFormat.sampleRate
        for (resource, kind) in [(source, "audio"), (resources.appendingPathComponent("meeting.mp4"), "video")] {
            let original = try Data(contentsOf: resource)
            let copy = root.appendingPathComponent("周会 & 评审." + resource.pathExtension)
            try original.write(to: copy)
            let id = try await app.importMedia(copy)
            try expect(try Data(contentsOf:copy) == original, "不修改原文件")
            try fm.removeItem(at: copy)
            let detail = try await waitForImport(id, app)
            try expect(detail["title"] as? String == "周会 & 评审" && detail["mediaKind"] as? String == kind, "文件名与来源")
            let dir = try store.folder(id)
            let audio = try AVAudioFile(forReading: dir.appendingPathComponent("recording.caf"))
            let format = audio.fileFormat
            try expect(format.sampleRate == 16000 && format.channelCount == 1 && format.streamDescription.pointee.mBitsPerChannel == 16, "转成标准音频")
            try expect(abs(Double(audio.length) / 16000 - expected) < 0.1, "按音轨计算时长，短音频正常保存")
            try expect(detail["hasRecording"] as? Bool == true && (detail["text"] as? String ?? "").contains("周五提交说明"), "源文件移走后可回听、查看逐字稿")
            try expect((detail["minutes"] as? String ?? "").contains("项目交付安排") && fm.fileExists(atPath:dir.appendingPathComponent("会议纪要.html").path), "自动归档纪要及 HTML")
        }
        try expect(store.list().count == 2 && app.current == nil, "同名文件分别归档")
        print("PASS media import: audio and video → normalized CAF → loopback transcription and minutes, HTML, preserved originals, cancellation and no-audio rejection")
    }

    @MainActor static func checkLocalMediaImport(_ root: URL) async throws {
        let app = Desktop()
        app.store = try Store(root)
        app.vault = FixtureVault()
        app.notifyMinutes = { _,_ in }
        let script = ##"/连接测试/ {print "# 导入语音测试"; print "确认转写连接正常。"}"##
        let args = String(decoding:try asJSON([script]), as:UTF8.self)
        try app.save(["mode":"cli", "cliPath":"/usr/bin/awk", "cliArgs":args, "asrEngine":"paraformer"])
        let id = try await app.importMedia(Bundle.main.resourceURL!.appendingPathComponent("meeting.mp4"))
        let result = try await waitForImport(id,app)
        try expect((result["text"] as? String ?? "").contains("连接测试"), "实际识别视频中的合成语音")
        try expect((result["minutes"] as? String ?? "").contains("确认转写连接正常"), "CLI 收到视频逐字稿")
        print("PASS MP4 with stereo AAC → bundled Paraformer → CLI fixture → saved transcript and minutes")
    }
}
