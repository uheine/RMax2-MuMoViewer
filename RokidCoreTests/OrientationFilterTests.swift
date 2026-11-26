import Testing
import simd
import Foundation
@testable import RokidCore

struct OrientationFilterTests {
    static let rate = 449.0
    static let g = SIMD3<Float>(0, 0, 9.81)

    /// Speist `seconds` lang gleiche Werte ein; liefert den nächsten Zeitstempel.
    @discardableResult
    static func feed(_ f: OrientationFilter, seconds: Double, gyro: SIMD3<Float>, accel: SIMD3<Float> = g, from t0: UInt64 = 0) -> UInt64 {
        let step = UInt64(1e9 / rate)
        var t = t0
        for _ in 0..<Int(seconds * rate) {
            f.update(SensorSample(timestampNs: t, accel: accel, gyro: gyro))
            t += step
        }
        return t
    }

    static func degrees(_ q: simd_quatf) -> Float {
        let w = min(1, abs(q.normalized.real))
        return 2 * acos(w) * 180 / .pi
    }

    @Test func staticSamplesStayLevel() {
        let f = OrientationFilter()
        Self.feed(f, seconds: 2, gyro: .zero)
        #expect(Self.degrees(f.orientation) < 0.5)
    }

    @Test func integratesConstantRotation() {
        let f = OrientationFilter()
        Self.feed(f, seconds: 1, gyro: SIMD3(0, 0, .pi / 2))
        let q = f.orientation
        #expect(abs(Self.degrees(q) - 90) < 2)
        #expect(q.axis.z > 0.99)
    }

    @Test func learnsGyroBiasAtRest() {
        let f = OrientationFilter()
        let bias = SIMD3<Float>(0.01, -0.005, 0.008)
        let t = Self.feed(f, seconds: 3, gyro: bias)
        #expect(f.isCalibrated)
        for i in 0..<3 { #expect(abs(f.gyroBias[i] - bias[i]) < 0.001) }
        let before = f.orientation
        Self.feed(f, seconds: 5, gyro: bias, from: t)
        #expect(Self.degrees(before.inverse * f.orientation) < 1)
    }

    @Test func ignoresBadTimestamps() {
        let f = OrientationFilter()
        let t = Self.feed(f, seconds: 0.5, gyro: SIMD3(0, 0, 1))
        let before = f.orientation
        let fast = SIMD3<Float>(0, 0, 5)
        f.update(SensorSample(timestampNs: t - 10_000_000, accel: Self.g, gyro: fast)) // rückwärts
        #expect(f.orientation == before)
        f.update(SensorSample(timestampNs: t + 500_000_000, accel: Self.g, gyro: fast)) // +0,5 s
        #expect(f.orientation == before)
    }

    @Test func staysLevelWithHeadUpAxis() {
        let f = OrientationFilter(up: SIMD3(0, 1, 0))
        Self.feed(f, seconds: 2, gyro: .zero, accel: SIMD3(0, 9.81, 0))
        #expect(Self.degrees(f.orientation) < 0.5)
    }

    @Test func resetReturnsToIdentity() {
        let f = OrientationFilter()
        Self.feed(f, seconds: 0.5, gyro: SIMD3(0, 0, 1))
        f.reset()
        #expect(Self.degrees(f.orientation) < 0.001)
    }
}
