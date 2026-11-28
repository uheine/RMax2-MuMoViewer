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

    /// Lücke zwischen den Innenkanten nebeneinanderliegender Bildschirme.
    public var gapDegrees: Float = 4
    /// Drehung jeder Fläche um ihre eigene senkrechte Achse, wenn mehrere nebeneinanderstehen:
    /// 0 = jede schaut zum Betrachter, + = flacher (Außenkanten weiter weg), − = stärker eingedreht.
    public var panelTurnDegrees: Float = 0
    public static let panelTurnRange: ClosedRange<Float> = -45...60

    /// Lage eines Bildschirms: seitliche Drehung um den Betrachter (+ = links)
    /// und Drehung der Fläche um ihre eigene Achse.
    public struct Placement: Sendable, Equatable {
        public var yawDegrees: Float
        public var turnDegrees: Float
    }

    private var halfWidth: Float { distance * tan(screenAngularWidthDegrees * .pi / 360) }

    /// Winkel von der Bildschirmmitte bis zur Innenkante bei Drehung `turn`.
    /// Gedreht rückt die Innenkante näher heran und überspannt mehr Winkel.
    private func innerEdgeDegrees(turn: Float) -> Float {
        let t = turn * .pi / 180
        let depth = max(distance - halfWidth * sin(t), 0.01)
        return atan(halfWidth * cos(t) / depth) * 180 / .pi
    }

    /// Bildschirme symmetrisch um geradeaus, Innenkanten genau `gapDegrees` auseinander.
    public func placements(count: Int) -> [Placement] {
        guard count > 1 else { return count == 1 ? [Placement(yawDegrees: 0, turnDegrees: 0)] : [] }
        let turn = min(max(panelTurnDegrees, Self.panelTurnRange.lowerBound), Self.panelTurnRange.upperBound)
        let step = 2 * innerEdgeDegrees(turn: turn) + gapDegrees
        let first = step * Float(count - 1) / 2
        return (0..<count).map { i in
            let yaw = first - step * Float(i)
            // Links (+) gegen, rechts (−) mit dem Uhrzeigersinn: Innenkanten bleiben einander zugewandt.
            return Placement(yawDegrees: yaw, turnDegrees: yaw > 0 ? -turn : (yaw < 0 ? turn : 0))
        }
    }

    /// Bildet das Einheitsquadrat (−1…1) auf den Bildschirm vor dem Betrachter ab,
    /// um `yawDegrees` zur Seite (+ = links) und um `turnDegrees` um die eigene Achse gedreht.
    public func quadModel(sourceAspect: Float, yawDegrees: Float = 0, turnDegrees: Float = 0) -> simd_float4x4 {
        let halfHeight = halfWidth / max(sourceAspect, 0.01)
        let scale = simd_float4x4(diagonal: SIMD4(halfWidth, halfHeight, 1, 1))
        let push = simd_float4x4(columns: (
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(0, 0, -distance, 1)))
        let a = elevationDegrees * .pi / 180
        let tilt = simd_float4x4(columns: (
            SIMD4(1, 0, 0, 0),
            SIMD4(0, cos(a), sin(a), 0),
            SIMD4(0, -sin(a), cos(a), 0),
            SIMD4(0, 0, 0, 1)))
        return Self.rotationY(yawDegrees) * tilt * push * Self.rotationY(turnDegrees) * scale
    }

    private static func rotationY(_ degrees: Float) -> simd_float4x4 {
        let y = degrees * .pi / 180
        return simd_float4x4(columns: (
            SIMD4(cos(y), 0, -sin(y), 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(sin(y), 0, cos(y), 0),
            SIMD4(0, 0, 0, 1)))
    }
}
