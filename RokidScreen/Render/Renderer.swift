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
            let sourceAspect = Float(tex.width) / Float(max(tex.height, 1))
            var mvp = geometry.projection() * pose.view(from: q) * geometry.quadModel(sourceAspect: sourceAspect)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&mvp, length: MemoryLayout<simd_float4x4>.stride, index: 0)
            encoder.setFragmentTexture(tex, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        if let drawable = view.currentDrawable { buffer.present(drawable) }
        buffer.commit()
    }
}
