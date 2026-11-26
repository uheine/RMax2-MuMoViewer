import CoreVideo
import MetalKit
import simd
import RokidCore

/// Zeichnet den Quellbildschirm als Fläche in fester Raumrichtung.
@MainActor
final class Renderer: NSObject, MTKViewDelegate {
    var pose = HeadPose()
    var geometry = ScreenGeometry()
    var predictionSeconds: Float = 0.02
    var stereoMode: StereoMode = .off

    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let poseProvider: () -> (q: simd_quatf, omega: SIMD3<Float>)
    private let frameProvider: () -> CVMetalTexture?

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat,
          pose: @escaping () -> (q: simd_quatf, omega: SIMD3<Float>),
          frame: @escaping () -> CVMetalTexture?) {
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "quadVertex")
        desc.fragmentFunction = library.makeFunction(name: "quadFragment")
        desc.colorAttachments[0].pixelFormat = pixelFormat
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        self.queue = queue
        self.pipeline = pipeline
        poseProvider = pose
        frameProvider = frame
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let frame = frameProvider(), let tex = CVMetalTextureGetTexture(frame) {
            nonisolated(unsafe) let held = frame
            buffer.addCompletedHandler { _ in withExtendedLifetime(held) {} }
            let p = poseProvider()  // so spät wie möglich lesen
            let q = HeadPose.predict(q: p.q, omega: p.omega, ahead: predictionSeconds)
            let textureAspect = Float(tex.width) / Float(max(tex.height, 1))
            let sourceAspect = stereoMode.eyeAspect(textureAspect: textureAspect)
            var mvp = geometry.projection() * pose.view(from: q) * geometry.quadModel(sourceAspect: sourceAspect)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&mvp, length: MemoryLayout<simd_float4x4>.stride, index: 0)
            encoder.setFragmentTexture(tex, index: 0)
            let target = pass.colorAttachments[0].texture
            let width = target?.width ?? Int(view.drawableSize.width)
            let height = target?.height ?? Int(view.drawableSize.height)
            for eye in 0..<stereoMode.eyeCount {
                let columns = stereoMode.viewportColumns(eye: eye, targetWidth: width)
                encoder.setViewport(MTLViewport(originX: Double(columns.x), originY: 0,
                                                width: Double(columns.width), height: Double(height),
                                                znear: 0, zfar: 1))
                var uvRect = stereoMode.uvRect(eye: eye)
                encoder.setVertexBytes(&uvRect, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        encoder.endEncoding()
        if let drawable = view.currentDrawable { buffer.present(drawable) }
        buffer.commit()
    }
}
