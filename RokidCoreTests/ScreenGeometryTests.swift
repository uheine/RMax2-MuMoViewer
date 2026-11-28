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

    static func yawOf(_ m: simd_float4x4, x: Float) -> Float {
        let p = simd_mul(m, SIMD4<Float>(x, 0, 0, 1))
        return deg(atan2(-p.x, -p.z))
    }

    @Test func placementsAreSymmetric() {
        var g = ScreenGeometry()
        g.screenAngularWidthDegrees = 36
        g.gapDegrees = 4
        #expect(g.placements(count: 0).isEmpty)
        #expect(g.placements(count: 1) == [.init(yawDegrees: 0, turnDegrees: 0)])
        let two = g.placements(count: 2)
        #expect(abs(two[0].yawDegrees - 20) < 1e-4 && abs(two[1].yawDegrees + 20) < 1e-4)
    }

    @Test(arguments: [Float(-30), 0, 30, 60])
    func innerEdgesKeepGapForAnyTurn(turn: Float) {
        var g = ScreenGeometry()
        g.gapDegrees = 6
        g.panelTurnDegrees = turn
        let p = g.placements(count: 2)
        let left = g.quadModel(sourceAspect: 16.0 / 9.0, yawDegrees: p[0].yawDegrees, turnDegrees: p[0].turnDegrees)
        let right = g.quadModel(sourceAspect: 16.0 / 9.0, yawDegrees: p[1].yawDegrees, turnDegrees: p[1].turnDegrees)
        let gap = Self.yawOf(left, x: 1) - Self.yawOf(right, x: -1)
        #expect(abs(gap - 6) < 0.01)
    }

    @Test func positiveTurnMakesScreensFlatter() {
        var g = ScreenGeometry()
        g.panelTurnDegrees = 20
        let p = g.placements(count: 2)
        let m = g.quadModel(sourceAspect: 16.0 / 9.0, yawDegrees: p[0].yawDegrees, turnDegrees: p[0].turnDegrees)
        let n = simd_mul(m, SIMD4<Float>(0, 0, 1, 0))
        // Normale des linken Bildschirms weicht um (Seitenwinkel − 20°) von geradeaus ab.
        #expect(abs(Self.deg(atan2(n.x, n.z)) - (p[0].yawDegrees - 20)) < 0.01)
    }

    @Test func yawTurnsScreenToTheLeft() {
        let g = ScreenGeometry()
        let m = g.quadModel(sourceAspect: 16.0 / 9.0, yawDegrees: 19)
        #expect(abs(Self.yawOf(m, x: 0) - 19) < 0.01)
        // Rechte Kante liegt 18° rechts der Mitte.
        #expect(abs(Self.yawOf(m, x: 1) - 1) < 0.01)
    }
}
