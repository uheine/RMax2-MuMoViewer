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
}
