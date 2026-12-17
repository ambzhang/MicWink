import AVFoundation
import CoreVideo
import Foundation
@main struct Video {
    static func main() async throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let noSound = root.appendingPathComponent("no-audio.mp4")
        let writer = try AVAssetWriter(outputURL: noSound, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let pix = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:320,kCVPixelBufferHeightKey as String:180])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<30 {
            for _ in 0..<1000 where !input.isReadyForMoreMediaData && writer.status == .writing {
                try await Task.sleep(nanoseconds:5_000_000)
            }
            guard input.isReadyForMoreMediaData,let pool=pix.pixelBufferPool else {throw CocoaError(.fileWriteUnknown)}
            var frame:CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil,pool,&frame)
            guard let x=frame else {throw CocoaError(.fileWriteUnknown)}
            CVPixelBufferLockBaseAddress(x,[])
            memset(CVPixelBufferGetBaseAddress(x),Int32(i*7),CVPixelBufferGetBytesPerRow(x)*180)
            CVPixelBufferUnlockBaseAddress(x,[])
            guard pix.append(x, withPresentationTime:CMTime(value:Int64(i),timescale:10)) else {throw writer.error ?? CocoaError(.fileWriteUnknown)}
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let err=writer.error {throw err}
        let comp=AVMutableComposition()
        for (type,url) in [(AVMediaType.video,noSound),(.audio,root.appendingPathComponent("sample.m4a"))] {
            let a=AVURLAsset(url:url)
            let t=try await a.loadTracks(withMediaType:type)[0]
            let track=comp.addMutableTrack(withMediaType:type,preferredTrackID:kCMPersistentTrackID_Invalid)!
            try track.insertTimeRange(try await t.load(.timeRange), of:t, at:.zero)
        }
        guard let session=AVAssetExportSession(asset:comp,presetName:AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }
        session.outputURL=root.appendingPathComponent("meeting.mp4")
        session.outputFileType = .mp4
        await session.export()
        if let err=session.error {throw err}
    }
}
