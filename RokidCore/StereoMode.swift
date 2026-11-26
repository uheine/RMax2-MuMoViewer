import Foundation
import simd

/// Wie die Brille das Bild bekommt.
/// - off: Brille im 2D-Modus, ein Bild für beide Augen.
/// - sideBySide: Brille im 3D-Modus, Quelle ist ein SBS-Video (links | rechts).
/// - duplicated: Brille im 3D-Modus, Quelle ist normales 2D (beide Augen sehen dasselbe).
public enum StereoMode: String, Sendable, CaseIterable, Equatable {
    case off, sideBySide, duplicated

    public var eyeCount: Int { self == .off ? 1 : 2 }

    /// Ausschnitt der Quelltextur für ein Auge: (x, y, Breite, Höhe) in 0…1.
    public func uvRect(eye: Int) -> SIMD4<Float> {
        switch self {
        case .off, .duplicated: SIMD4(0, 0, 1, 1)
        case .sideBySide: SIMD4(eye == 0 ? 0 : 0.5, 0, 0.5, 1)
        }
    }

    /// Seitenverhältnis des Bildes, das ein Auge sieht.
    /// Full-SBS (z. B. 3840×1080, Verhältnis > 2,5) wird halbiert,
    /// Half-SBS (1920×1080, horizontal gestaucht) behält sein Verhältnis.
    public func eyeAspect(textureAspect: Float) -> Float {
        guard self == .sideBySide, textureAspect > 2.5 else { return textureAspect }
        return textureAspect / 2
    }

    /// Viewport-Ausschnitt eines Auges im Zielbild: (x, Breite) in Pixeln.
    public func viewportColumns(eye: Int, targetWidth: Int) -> (x: Int, width: Int) {
        guard eyeCount == 2 else { return (0, targetWidth) }
        let half = targetWidth / 2
        return (eye == 0 ? 0 : half, half)
    }
}
