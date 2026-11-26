import Testing
import simd
@testable import RokidCore

/// Messwerte am Gerät (26.11.2026, Roh-Drehung je Geräteachse):
/// rechts drehen → Y −47°, nach oben nicken → X +26°, rechts neigen → Z −42°.
struct ImuAxisMappingTests {
    let m = ImuAxisMapping.rokidMax2

    @Test func mapsYawToHeadY() {
        let head = m.apply(SIMD3(0, -1, 0))  // Kopf nach rechts drehen
        #expect(head.y < -0.99 && abs(head.x) < 0.01 && abs(head.z) < 0.01)
    }

    @Test func mapsPitchToHeadX() {
        let head = m.apply(SIMD3(1, 0, 0))  // nach oben nicken
        #expect(head.x > 0.99 && abs(head.y) < 0.01 && abs(head.z) < 0.01)
    }

    @Test func mapsRollToHeadZ() {
        let head = m.apply(SIMD3(0, 0, -1))  // nach rechts neigen
        #expect(head.z < -0.99 && abs(head.x) < 0.01 && abs(head.y) < 0.01)
    }

    @Test func isProperRotation() {
        let mat = simd_float3x3(m.apply(SIMD3(1, 0, 0)), m.apply(SIMD3(0, 1, 0)), m.apply(SIMD3(0, 0, 1)))
        #expect(abs(simd_determinant(mat) - 1) < 1e-6)
    }

    /// Prüft `apply` selbst: Bei der Identität fiele ein Fehler in Index oder Vorzeichen nicht auf.
    @Test func applyPermutesAndFlipsAxes() {
        let swapped = ImuAxisMapping(index: (2, 0, 1), sign: SIMD3(1, -1, 1))
        #expect(swapped.apply(SIMD3(10, 20, 30)) == SIMD3(30, -10, 20))
    }
}
