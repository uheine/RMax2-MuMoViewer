import AVFoundation
import CoreImage
import VideoToolbox

enum ConvertError: LocalizedError {
    case noVideoTrack
    case notStereo
    case readerFailed(String)
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: "Keine Videospur gefunden"
        case .notStereo: "Das Video enthält keine zwei Augenansichten (kein Spatial Video)"
        case .readerFailed(let t): "Lesen fehlgeschlagen: \(t)"
        case .writerFailed(let t): "Schreiben fehlgeschlagen: \(t)"
        }
    }
}

/// Wandelt ein Apple-Spatial-Video (MV-HEVC) in ein Full-SBS-Video (links | rechts, HEVC) um.
/// Audio wird unverändert übernommen.
final class SpatialConverter: Sendable {
    private let context = CIContext()

    func convert(from input: URL, to output: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: input)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw ConvertError.noVideoTrack }
        let audioTrack = try await asset.loadTracks(withMediaType: .audio).first
        let size = try await videoTrack.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        let transform = try await videoTrack.load(.preferredTransform)

        try? FileManager.default.removeItem(at: output)
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)

        let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            AVVideoDecompressionPropertiesKey: [
                kVTDecompressionPropertyKey_RequestedMVHEVCVideoLayerIDs as String: [0, 1],
            ],
        ])
        let videoProvider = reader.outputProvider(for: videoOut)

        let width = Int(size.width) * 2, height = Int(size.height)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 30_000_000],
        ])
        videoIn.transform = transform
        let videoReceiver = writer.inputPixelBufferReceiver(for: videoIn, pixelBufferAttributes: .init(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
            size: CVImageSize(width: width, height: height)))

        var audioProvider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>?
        var audioReceiver: AVAssetWriterInput.SampleBufferReceiver?
        if let audioTrack {
            audioProvider = reader.outputProvider(for: AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil))
            audioReceiver = writer.inputReceiver(for: AVAssetWriterInput(mediaType: .audio, outputSettings: nil))
        }

        do {
            try reader.start()
            try writer.start()
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
        writer.startSession(atSourceTime: .zero)

        // Video und Audio laufen als eigene Tasks, damit sich die Spuren nicht gegenseitig blockieren.
        let videoTask = Task { [self] in
            defer { videoReceiver.finish() }
            while let sample = try await videoProvider.next() {
                try Task.checkCancellation()
                let frame = try compose(sample, pool: videoReceiver.pixelBufferPool, width: width, height: height)
                try await videoReceiver.append(frame, with: sample.presentationTimeStamp)
                if duration > 0 { progress(min(sample.presentationTimeStamp.seconds / duration, 1)) }
            }
        }
        var audioTask: Task<Void, Error>?
        if let audioProvider, let audioReceiver {
            audioTask = Task {
                defer { audioReceiver.finish() }
                while let sample = try await audioProvider.next() {
                    try Task.checkCancellation()
                    try await audioReceiver.append(sample)
                }
            }
        }
        let tasks = [videoTask, audioTask].compactMap { $0 }

        do {
            try await withTaskCancellationHandler {
                for task in tasks { try await task.value }
            } onCancel: {
                tasks.forEach { $0.cancel() }
            }
        } catch {
            tasks.forEach { $0.cancel() }
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }

        if reader.status == .failed {
            writer.cancelWriting()
            throw ConvertError.readerFailed(reader.error?.localizedDescription ?? "unbekannt")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ConvertError.writerFailed(writer.error?.localizedDescription ?? "unbekannt")
        }
        progress(1)
    }

    /// Legt linkes und rechtes Auge nebeneinander in einen neuen Pixelpuffer.
    private func compose(_ sample: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>,
                         pool: CVMutablePixelBuffer.Pool?, width: Int, height: Int) throws -> CVReadOnlyPixelBuffer {
        guard case .taggedBuffers(let tagged) = sample.content else { throw ConvertError.notStereo }
        var left: CVReadOnlyPixelBuffer?, right: CVReadOnlyPixelBuffer?
        for item in tagged {
            guard case .pixelBuffer(let buffer) = item.content else { continue }
            if item.tags.contains(.stereoView(.leftEye)) { left = buffer }
            if item.tags.contains(.stereoView(.rightEye)) { right = buffer }
        }
        guard let left, let right else { throw ConvertError.notStereo }
        guard let pool else { throw ConvertError.writerFailed("kein Pixelpuffer-Pool") }
        let out = try pool.makeMutablePixelBuffer()
        let eyeWidth = CGFloat(width / 2)
        let leftImage = left.withUnsafeBuffer { CIImage(cvPixelBuffer: $0) }
        let rightImage = right.withUnsafeBuffer { CIImage(cvPixelBuffer: $0) }
        let combined = rightImage.transformed(by: CGAffineTransform(translationX: eyeWidth, y: 0)).composited(over: leftImage)
        out.withUnsafeBuffer { buffer in
            context.render(combined, to: buffer, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        }
        return CVReadOnlyPixelBuffer(out)
    }
}
