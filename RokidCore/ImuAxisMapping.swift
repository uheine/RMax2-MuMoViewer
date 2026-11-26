import simd

/// Bildet Geräteachsen auf Kopfachsen ab: X rechts, Y oben, −Z Blickrichtung (Rechtssystem).
public struct ImuAxisMapping: Sendable, Equatable {
    /// Für jede Kopfachse: Index der Geräteachse und Vorzeichen.
    public let index: (Int, Int, Int)
    public let sign: SIMD3<Float>

    public init(index: (Int, Int, Int), sign: SIMD3<Float>) {
        self.index = index
        self.sign = sign
    }

    public func apply(_ v: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(v[index.0], v[index.1], v[index.2]) * sign
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.index == b.index && a.sign == b.sign
    }

    /// Am Gerät gemessen (26.11.2026): Geräteachsen entsprechen bereits den Kopfachsen.
    public static let rokidMax2 = ImuAxisMapping(index: (0, 1, 2), sign: SIMD3(1, 1, 1))
}
