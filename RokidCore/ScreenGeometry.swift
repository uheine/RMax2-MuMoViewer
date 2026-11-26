import Foundation
import simd

/// Sichtfeld der Brille und Lage/Größe des virtuellen Bildschirms.
public struct ScreenGeometry: Sendable, Equatable {
    public var diagonalFovDegrees: Float = 50
    public var aspect: Float = 16.0 / 9.0
    public var screenAngularWidthDegrees: Float = 36
    public var distance: Float = 2.0
    /// Höhe der Bildschirmmitte über (+) bzw. unter (−) der Geradeaus-Richtung.
    public var elevationDegrees: Float = 0

    public init() {}

    private var tanHalfDiagonal: Float { tan(diagonalFovDegrees * .pi / 360) }
    private var diagonalUnits: Float { (aspect * aspect + 1).squareRoot() }

    public var verticalFovRadians: Float { 2 * atan(tanHalfDiagonal / diagonalUnits) }
    public var horizontalFovRadians: Float { 2 * atan(tanHalfDiagonal * aspect / diagonalUnits) }

    /// Perspektive für Metal (Clip-z 0…1), Rechtssystem.
    public func projection(near: Float = 0.1, far: Float = 100) -> simd_float4x4 {
        let y = 1 / tan(verticalFovRadians / 2)
        let x = y / aspect
        let z = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4(x, 0, 0, 0),
            SIMD4(0, y, 0, 0),
            SIMD4(0, 0, z, -1),
            SIMD4(0, 0, z * near, 0)))
    }

    /// Bildet das Einheitsquadrat (−1…1) auf den Bildschirm vor dem Betrachter ab.
    public func quadModel(sourceAspect: Float) -> simd_float4x4 {
        let halfWidth = distance * tan(screenAngularWidthDegrees * .pi / 360)
        let halfHeight = halfWidth / max(sourceAspect, 0.01)
        let place = simd_float4x4(columns: (
            SIMD4(halfWidth, 0, 0, 0),
            SIMD4(0, halfHeight, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(0, 0, -distance, 1)))
        let a = elevationDegrees * .pi / 180
        let tilt = simd_float4x4(columns: (
            SIMD4(1, 0, 0, 0),
            SIMD4(0, cos(a), sin(a), 0),
            SIMD4(0, -sin(a), cos(a), 0),
            SIMD4(0, 0, 0, 1)))
        return tilt * place
    }
}
