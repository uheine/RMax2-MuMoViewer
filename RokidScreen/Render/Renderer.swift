import CoreVideo
import MetalKit
import simd
import RokidCore

/// Zeichnet die Quellbildschirme als Flächen in fester Raumrichtung, nebeneinander von links nach rechts.
@MainActor
final class Renderer: NSObject, MTKViewDelegate {
    var pose = HeadPose()
    var geometry = ScreenGeometry()
    var predictionSeconds: Float = 0.02
    var stereoMode: StereoMode = .off

    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let poseProvider: () -> (q: simd_quatf, omega: SIMD3<Float>)
    private let framesProvider: () -> [CVMetalTexture?]

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat,
          pose: @escaping () -> (q: simd_quatf, omega: SIMD3<Float>),
          frames: @escaping () -> [CVMetalTexture?]) {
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
        framesProvider = frames
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let frames = framesProvider()
        let textures = frames.map { $0.flatMap(CVMetalTextureGetTexture) }
        if textures.contains(where: { $0 != nil }) {
            nonisolated(unsafe) let held = frames
            buffer.addCompletedHandler { _ in withExtendedLifetime(held) {} }
            let p = poseProvider()  // so spät wie möglich lesen
            let q = HeadPose.predict(q: p.q, omega: p.omega, ahead: predictionSeconds)
            let viewProjection = geometry.projection() * pose.view(from: q)
            let placements = geometry.placements(count: textures.count)
            let target = pass.colorAttachments[0].texture
            let width = target?.width ?? Int(view.drawableSize.width)
            let height = target?.height ?? Int(view.drawableSize.height)
            encoder.setRenderPipelineState(pipeline)
            for eye in 0..<stereoMode.eyeCount {
                let columns = stereoMode.viewportColumns(eye: eye, targetWidth: width)
                encoder.setViewport(MTLViewport(originX: Double(columns.x), originY: 0,
                                                width: Double(columns.width), height: Double(height),
                                                znear: 0, zfar: 1))
                var uvRect = stereoMode.uvRect(eye: eye)
                encoder.setVertexBytes(&uvRect, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                for (tex, place) in zip(textures, placements) {
                    guard let tex else { continue }
                    let textureAspect = Float(tex.width) / Float(max(tex.height, 1))
                    let sourceAspect = stereoMode.eyeAspect(textureAspect: textureAspect)
                    var mvp = viewProjection * geometry.quadModel(sourceAspect: sourceAspect, yawDegrees: place.yawDegrees,
                                                                        turnDegrees: place.turnDegrees)
                    encoder.setVertexBytes(&mvp, length: MemoryLayout<simd_float4x4>.stride, index: 0)
                    encoder.setFragmentTexture(tex, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                }
            }
        }
        encoder.endEncoding()
        if let drawable = view.currentDrawable { buffer.present(drawable) }
        buffer.commit()
    }
}
