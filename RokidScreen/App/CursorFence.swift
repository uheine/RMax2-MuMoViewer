import AppKit

/// Hält den Mauszeiger vom Monitor der Brille fern, solange die App ihn belegt.
/// So verhält sich die Brille nicht wie ein zusätzlicher Arbeitsbildschirm.
@MainActor
final class CursorFence {
    private var blocked: CGDirectDisplayID?
    private var monitors: [Any] = []
    private var lastGood: CGPoint?

    private static let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]

    /// `nil` hebt die Sperre auf.
    func update(blocked id: CGDirectDisplayID?) {
        blocked = id
        if id == nil {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            lastGood = nil
            return
        }
        if monitors.isEmpty {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: Self.events, handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: Self.events, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.check() }
                return event
            }) { monitors.append(m) }
        }
        check()
    }

    private func check() {
        guard let blocked, let location = CGEvent(source: nil)?.location else { return }
        let bounds = CGDisplayBounds(blocked)
        guard bounds.contains(location) else {
            lastGood = location
            return
        }
        let target = lastGood ?? Self.fallback(excluding: blocked)
        CGWarpMouseCursorPosition(target)
        // Ohne das friert der Zeiger nach dem Versetzen kurz ein.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Mitte des ersten anderen Monitors (globale Koordinaten, Ursprung oben links).
    private static func fallback(excluding id: CGDirectDisplayID) -> CGPoint {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let other = ids.first { $0 != id } ?? CGMainDisplayID()
        let b = CGDisplayBounds(other)
        return CGPoint(x: b.midX, y: b.midY)
    }
}
