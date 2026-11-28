import AppKit
import CoreMedia
import CoreVideo
import Metal
import os
import ScreenCaptureKit
import RokidCore

/// Nimmt einen Monitor per ScreenCaptureKit auf und hält nur den neuesten Frame als Metal-Textur.
final class ScreenSource: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private struct Shared {
        var frame: CVMetalTexture?
        var state: CaptureState = .idle
    }

    private let shared = OSAllocatedUnfairLock(uncheckedState: Shared())
    private let queue = DispatchQueue(label: "RokidMuMoViewer.capture", qos: .userInteractive)
    private var textureCache: CVMetalTextureCache?
    private var stream: SCStream?
    var onStateChange: (@Sendable (CaptureState) -> Void)?

    init(device: MTLDevice) {
        super.init()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
    }

    var state: CaptureState { shared.withLock { $0.state } }

    /// Neuester Frame. Der Aufrufer muss ihn halten, bis die GPU fertig ist,
    /// sonst kann SCK den Pixelpuffer schon wiederverwenden.
    func latestFrame() -> CVMetalTexture? {
        shared.withLockUnchecked { $0.frame }
    }

    /// Alle Monitore außer der Brille selbst.
    @MainActor static func availableDisplays() async throws -> [SCDisplay] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let rokidIDs = Set(Self.rokidDisplayIDs())
        return content.displays.filter { !rokidIDs.contains($0.displayID) }
    }

    @MainActor static func rokidDisplayIDs() -> [CGDirectDisplayID] {
        let entries = NSScreen.screens.compactMap { s -> (id: CGDirectDisplayID, name: String)? in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (n.uint32Value, s.localizedName)
        }
        return entries.filter { DisplayFinder.isRokid(name: $0.name) }.map(\.id)
    }

    @MainActor func start(display: SCDisplay) async {
        await stopStream()
        let config = SCStreamConfiguration()
        if let mode = CGDisplayCopyDisplayMode(display.displayID) {
            config.width = mode.pixelWidth
            config.height = mode.pixelHeight
        } else {
            config.width = display.width * 2
            config.height = display.height * 2
        }
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = true
        config.queueDepth = 3
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await s.startCapture()
            stream = s
            setState(.running)
        } catch {
            setState(CaptureState.from(error: error))
        }
    }

    @MainActor func stop() async {
        await stopStream()
        setState(.idle)
    }

    /// Beendet den Stream, ohne einen Zustand zu melden (sonst sähe ein Neustart kurz wie „bereit“ aus).
    @MainActor private func stopStream() async {
        if let s = stream {
            stream = nil
            try? await s.stopCapture()
        }
        shared.withLockUnchecked { $0.frame = nil }
    }

    private func setState(_ s: CaptureState) {
        shared.withLock { $0.state = s }
        onStateChange?(s)
    }

    // MARK: SCStreamOutput / SCStreamDelegate

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let cache = textureCache,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var tex: CVMetalTexture?
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        guard CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixels, nil,
                                                        .bgra8Unorm, w, h, 0, &tex) == kCVReturnSuccess,
              let tex else { return }
        shared.withLockUnchecked { $0.frame = tex }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Nur reagieren, wenn der gemeldete Stream noch der aktuelle ist, nicht ein schon ersetzter.
        let stopped = ObjectIdentifier(stream)
        let state = CaptureState.from(error: error)
        Task { @MainActor in
            guard let current = self.stream, ObjectIdentifier(current) == stopped else { return }
            self.stream = nil
            self.setState(state)
        }
    }
}
