/// Ablaufzustand der Darstellung. `starting` verhindert doppelte Starts während der Awaits.
public enum RunPhase: Equatable, Sendable {
    case idle, starting, running

    /// Nächster Zustand für „Start“, oder `nil`, wenn schon gestartet wird oder läuft.
    public func beginStart() -> RunPhase? { self == .idle ? .starting : nil }

    /// Prüfung nach den Awaits des Starts: Brille und ihr Monitor müssen noch da sein.
    public static func startFailure(rokidPresent: Bool, sensor: SensorConnection) -> String? {
        if !rokidPresent { return "Monitor „Rokid Max 2“ nicht gefunden" }
        if sensor == .disconnected { return "Brille getrennt" }
        return nil
    }
}

extension CaptureState {
    /// Meldung für das Menü, die auch nach dem Stoppen stehen bleibt.
    public var errorMessage: String? {
        switch self {
        case .permissionDenied: "Bildschirmaufnahme in den Systemeinstellungen erlauben"
        case .failed(let text): "Aufnahme fehlgeschlagen: \(text)"
        case .idle, .running: nil
        }
    }
}
