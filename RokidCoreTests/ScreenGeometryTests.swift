import Testing
import simd
@testable import RokidCore

struct ScreenGeometryTests {
    static func deg(_ r: Float) -> Float { r * 180 / .pi }

    @Test func verticalFovFromDiagonal() {
        let g = ScreenGeometry()
        #expect(abs(Self.deg(g.verticalFovRadians) - 25.75) < 0.05)
        #expect(abs(Self.deg(g.horizontalFovRadians) - 44.2) < 0.1)
    }

    @Test func quadSpansConfiguredAngle() {
        let g = ScreenGeometry()
        let m = g.quadModel(sourceAspect: 16.0 / 9.0)
        for x: Float in [-1, 1] {
            let p = simd_mul(m, SIMD4<Float>(x, 0, 0, 1))
            #expect(abs(p.z + 2) < 1e-5)
            #expect(abs(Self.deg(atan(p.x / -p.z)) - 18 * x) < 0.01)
        }
    }

    @Test func elevationTiltsScreenAroundViewer() {
        var g = ScreenGeometry()
        g.elevationDegrees = -10
        let c = simd_mul(g.quadModel(sourceAspect: 16.0 / 9.0), SIMD4<Float>(0, 0, 0, 1))
        #expect(abs(Self.deg(atan2(c.y, -c.z)) - -10) < 0.01)
        #expect(abs(simd_length(SIMD3(c.x, c.y, c.z)) - 2) < 1e-5)
        // Bildschirm bleibt dem Betrachter zugewandt: Normale zeigt zum Ursprung
        let n = simd_mul(g.quadModel(sourceAspect: 16.0 / 9.0), SIMD4<Float>(0, 0, 1, 0))
        #expect(simd_dot(simd_normalize(SIMD3(n.x, n.y, n.z)), -simd_normalize(SIMD3(c.x, c.y, c.z))) > 0.999)
    }

    @Test func screenCenterStaysFixedWhenHeadTurns() {
        let g = ScreenGeometry()
        let pose = HeadPose()
        let right20 = simd_quatf(angle: -20 * .pi / 180, axis: SIMD3(0, 1, 0))
        let clip = g.projection() * pose.view(from: right20) * g.quadModel(sourceAspect: 16.0 / 9.0)
            * SIMD4<Float>(0, 0, 0, 1)
        #expect(clip.x / clip.w < 0)
        #expect(clip.z / clip.w > 0 && clip.z / clip.w < 1)
    }
}
