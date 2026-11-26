import Testing
import simd
@testable import RokidCore

struct SensorPacketTests {
    static let recordedHex = "11 94 ff 85 9c 1b 00 00 00 8e 70 53 be 4f c1 f9 40 3d c8 b9 40 f4 ed bc bd 29 3c 45 bd f8 57 89 3d 9a 99 01 c1 00 80 d3 c2 66 66 06 c1 00 00 00"

    static func bytes(_ hex: String, paddedTo count: Int = 64) -> [UInt8] {
        var b = hex.split(separator: " ").map { UInt8($0, radix: 16)! }
        while b.count < count { b.append(0) }
        return b
    }

    @Test func parsesRecordedPacket() throws {
        let b = Self.bytes(Self.recordedHex)
        let s = try #require(b.withUnsafeBytes { SensorPacket.parse($0) })
        #expect(s.timestampNs == 0x1b9c85ff94)
        #expect(abs(s.accel.x - -0.2065) < 0.001)
        #expect(abs(s.accel.y - 7.805) < 0.001)
        #expect(abs(s.accel.z - 5.806) < 0.001)
        #expect(abs(simd_length(s.accel) - 9.73) < 0.02)
    }

    @Test func rejectsWrongType() {
        var b = Self.bytes(Self.recordedHex)
        b[0] = 4
        #expect(b.withUnsafeBytes { SensorPacket.parse($0) } == nil)
    }

    @Test func rejectsShortPacket() {
        let b = Array(Self.bytes(Self.recordedHex).prefix(46))
        #expect(b.withUnsafeBytes { SensorPacket.parse($0) } == nil)
    }
}
