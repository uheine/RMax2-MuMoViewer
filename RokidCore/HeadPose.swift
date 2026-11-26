import simd

/// Kopflage relativ zu einer Bezugsrichtung. Rechtssystem, Blick nach −Z, Y oben.
/// `q` dreht Kopf- in Weltkoordinaten.
public struct HeadPose: Sendable {
    public var reference = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    public init() {}

    /// Rechnet die Lage um `ahead` Sekunden mit der Drehrate `omega` (Kopfkoordinaten) voraus.
    public static func predict(q: simd_quatf, omega: SIMD3<Float>, ahead: Float) -> simd_quatf {
        let rate = simd_length(omega)
        guard rate > 0, ahead > 0 else { return q }
        return (q * simd_quatf(angle: rate * ahead, axis: omega / rate)).normalized
    }

    /// Übernimmt nur das Gieren der aktuellen Lage als neue Geradeaus-Richtung.
    public mutating func recenter(current q: simd_quatf) {
        let f = q.act(SIMD3<Float>(0, 0, -1))
        let yaw = atan2(-f.x, -f.z)
        reference = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
    }

    /// Sichtmatrix (Welt → Kamera) für die Kopflage `q`.
    public func view(from q: simd_quatf) -> simd_float4x4 {
        simd_float4x4((reference.inverse * q).inverse)
    }
}
