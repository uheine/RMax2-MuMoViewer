import Testing
import Foundation
import ScreenCaptureKit
@testable import RokidCore

struct CaptureStateTests {
    @Test func mapsTccErrorToPermissionDenied() {
        #expect(CaptureState.from(error: SCStreamError(.userDeclined)) == .permissionDenied)
        let ns = NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userDeclined.rawValue)
        #expect(CaptureState.from(error: ns) == .permissionDenied)
    }

    @Test func mapsOtherErrorsToFailed() {
        let e = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "kaputt"])
        #expect(CaptureState.from(error: e) == .failed("kaputt"))
        if case .failed = CaptureState.from(error: SCStreamError(.noDisplayList)) {} else {
            Issue.record("noDisplayList sollte .failed sein")
        }
    }

    @Test func successfulRefreshClearsErrorsButKeepsRunning() {
        #expect(CaptureState.permissionDenied.afterSuccessfulRefresh == .idle)
        #expect(CaptureState.failed("x").afterSuccessfulRefresh == .idle)
        #expect(CaptureState.running.afterSuccessfulRefresh == .running)
        #expect(CaptureState.idle.afterSuccessfulRefresh == .idle)
    }

    @Test func combinesSeveralStreams() {
        #expect(CaptureState.combined([]) == .idle)
        #expect(CaptureState.combined([.running, .idle]) == .running)
        #expect(CaptureState.combined([.running, .failed("x")]) == .failed("x"))
        #expect(CaptureState.combined([.idle, .permissionDenied]) == .permissionDenied)
    }
}
