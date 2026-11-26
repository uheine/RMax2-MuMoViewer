import simd

/// Ein Sensormesswert der Rokid Max 2 (Paket Typ 17), Achsen wie vom Gerät geliefert.
public struct SensorSample: Sendable, Equatable {
    public let timestampNs: UInt64
    public let accel: SIMD3<Float>   // m/s²
    public let gyro: SIMD3<Float>    // rad/s
    public let keys: UInt8

    public init(timestampNs: UInt64, accel: SIMD3<Float>, gyro: SIMD3<Float>, keys: UInt8 = 0) {
        self.timestampNs = timestampNs
        self.accel = accel
        self.gyro = gyro
        self.keys = keys
    }
}

public enum SensorPacket {
    public static let type: UInt8 = 17
    public static let minimumLength = 47

    /// Zerlegt ein HID-Eingangspaket. Liefert `nil` bei falschem Typ oder zu kurzem Paket.
    public static func parse(_ bytes: UnsafeRawBufferPointer) -> SensorSample? {
        guard bytes.count >= minimumLength, bytes[0] == type else { return nil }
        func f32(_ o: Int) -> Float {
            Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: o, as: UInt32.self)))
        }
        func vec(_ o: Int) -> SIMD3<Float> { SIMD3(f32(o), f32(o + 4), f32(o + 8)) }
        let ts = UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: 1, as: UInt64.self))
        return SensorSample(timestampNs: ts, accel: vec(9), gyro: vec(21), keys: bytes[45])
    }
}
