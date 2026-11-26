import simd

/// Mahony-Filter ohne Integralanteil mit Gyro-Nullpunktnachführung in Ruhephasen.
/// `orientation` dreht Körper- in Weltkoordinaten. Nicht threadsicher: nur von einem Thread aus benutzen.
public final class OrientationFilter {
    public static let gravity: Float = 9.81

    public let kp: Float
    public let restGyroThreshold: Float
    public let restAccelTolerance: Float
    public let restDuration: Double
    /// Richtung, in die der Beschleunigungsmesser in Ruhe und aufrechter Lage zeigt.
    public let up: SIMD3<Float>
    public static let biasAlpha: Float = 0.02
    public static let maxStep: Double = 0.1

    public private(set) var orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    public private(set) var angularVelocity = SIMD3<Float>.zero
    public private(set) var gyroBias = SIMD3<Float>.zero
    public private(set) var isCalibrated = false

    private var lastTimestamp: UInt64?
    private var restTime: Double = 0

    public init(kp: Float = 1.0, restGyroThreshold: Float = 0.02, restAccelTolerance: Float = 0.3,
                restDuration: Double = 1.0, up: SIMD3<Float> = SIMD3(0, 0, 1)) {
        self.kp = kp
        self.restGyroThreshold = restGyroThreshold
        self.restAccelTolerance = restAccelTolerance
        self.restDuration = restDuration
        self.up = simd_normalize(up)
    }

    public func update(_ s: SensorSample) {
        defer { lastTimestamp = s.timestampNs }
        guard let last = lastTimestamp, s.timestampNs > last else { return }
        let dt = Double(s.timestampNs - last) / 1e9
        guard dt <= Self.maxStep else { return }

        let accelNorm = simd_length(s.accel)
        let still = simd_length(s.gyro - gyroBias) < restGyroThreshold
            && abs(accelNorm - Self.gravity) < restAccelTolerance
        restTime = still ? restTime + dt : 0
        if restTime >= restDuration {
            gyroBias += Self.biasAlpha * (s.gyro - gyroBias)
            isCalibrated = true
        }

        var omega = s.gyro - gyroBias
        angularVelocity = omega
        if abs(accelNorm - Self.gravity) < 3 {
            let v = orientation.inverse.act(up)
            omega += kp * simd_cross(s.accel / accelNorm, v)
        }
        let angle = simd_length(omega) * Float(dt)
        if angle > 0 {
            orientation = (orientation * simd_quatf(angle: angle, axis: omega / simd_length(omega))).normalized
        }
    }

    public func reset() {
        orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        angularVelocity = .zero
        lastTimestamp = nil
        restTime = 0
    }
}
