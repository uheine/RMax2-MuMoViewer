import Foundation
import ScreenCaptureKit

public enum CaptureState: Equatable, Sendable {
    case idle, running, permissionDenied, failed(String)

    /// Fehlende Bildschirmaufnahme-Freigabe wird eigens gemeldet, damit das Menü einen Hinweis zeigen kann.
    public static func from(error: Error) -> CaptureState {
        let ns = error as NSError
        if ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.Code.userDeclined.rawValue {
            return .permissionDenied
        }
        return .failed(ns.localizedDescription)
    }

    /// Nach einer gelungenen Monitorabfrage sind frühere Fehler überholt; eine laufende Aufnahme bleibt.
    public var afterSuccessfulRefresh: CaptureState {
        self == .running ? .running : .idle
    }

    /// Gesamtzustand mehrerer gleichzeitiger Aufnahmen: erster Fehler, sonst „läuft“, sobald eine läuft.
    public static func combined(_ states: [CaptureState]) -> CaptureState {
        if let error = states.first(where: { $0 == .permissionDenied || $0.isFailure }) { return error }
        return states.contains(.running) ? .running : .idle
    }

    private var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}
