/// Ereignisse des HID-Managers, von IOKit getrennt, damit die Zustandslogik testbar ist.
public enum HIDEvent: Sendable { case matched, removed }

public enum SensorConnection: Equatable, Sendable {
    case searching, connected, disconnected

    public func next(after event: HIDEvent) -> SensorConnection {
        switch event {
        case .matched: .connected
        case .removed: .disconnected
        }
    }
}
