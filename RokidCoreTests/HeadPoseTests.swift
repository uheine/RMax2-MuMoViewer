import Testing
import simd
@testable import RokidCore

struct HeadPoseTests {
    static func rad(_ d: Float) -> Float { d * .pi / 180 }
    static func deg(_ r: Float) -> Float { r * 180 / .pi }

    @Test func predictAheadIntegratesOmega() {
        let q = HeadPose.predict(q: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), omega: SIMD3(0, 1, 0), ahead: 0.02)
        #expect(abs(Self.deg(q.angle) - 1.146) < 0.01)
        #expect(q.axis.y > 0.999)
    }

    @Test func predictWithoutMotionKeepsPose() {
        let q0 = simd_quatf(angle: 0.3, axis: SIMD3(0, 1, 0))
        let q = HeadPose.predict(q: q0, omega: .zero, ahead: 0.02)
        #expect(simd_length(q.vector - q0.vector) < 1e-6)
    }

    @Test func recenterKeepsOnlyYaw() {
        let yaw = simd_quatf(angle: Self.rad(30), axis: SIMD3(0, 1, 0))
        let pitch = simd_quatf(angle: Self.rad(10), axis: SIMD3(1, 0, 0))
        let q = yaw * pitch
        var pose = HeadPose()
        pose.recenter(current: q)
        // Blickrichtung in der Kamera = Inverse der Sicht angewandt auf −Z
        let v = pose.view(from: q)
        let forward = simd_mul(v.inverse, SIMD4<Float>(0, 0, -1, 0))
        let viewYaw = Self.deg(atan2(-forward.x, -forward.z))
        let viewPitch = Self.deg(asin(forward.y))
        #expect(abs(viewYaw) < 0.01)
        #expect(abs(viewPitch - 10) < 0.01)
    }
}
