import Testing
@testable import RokidCore

struct RunPhaseTests {
    @Test func doubleStartIsRejected() {
        #expect(RunPhase.idle.beginStart() == .starting)
        #expect(RunPhase.starting.beginStart() == nil)
        #expect(RunPhase.running.beginStart() == nil)
    }

    @Test func startRecheckRejectsMissingScreenOrGlasses() {
        #expect(RunPhase.startFailure(rokidPresent: false, sensor: .connected) == "Monitor „Rokid Max 2“ nicht gefunden")
        #expect(RunPhase.startFailure(rokidPresent: true, sensor: .disconnected) == "Brille getrennt")
        #expect(RunPhase.startFailure(rokidPresent: true, sensor: .connected) == nil)
    }

    @Test func captureErrorsKeepAMessage() {
        #expect(CaptureState.failed("kaputt").errorMessage == "Aufnahme fehlgeschlagen: kaputt")
        #expect(CaptureState.permissionDenied.errorMessage == "Bildschirmaufnahme in den Systemeinstellungen erlauben")
        #expect(CaptureState.idle.errorMessage == nil)
        #expect(CaptureState.running.errorMessage == nil)
    }
}
