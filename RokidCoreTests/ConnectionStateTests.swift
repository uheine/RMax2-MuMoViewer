import Testing
@testable import RokidCore

struct ConnectionStateTests {
    @Test func reportsDisconnectThenReconnect() {
        var c = SensorConnection.searching
        c = c.next(after: .matched)
        #expect(c == .connected)
        c = c.next(after: .removed)
        #expect(c == .disconnected)
        c = c.next(after: .matched)
        #expect(c == .connected)
    }

    @Test func removalWhileSearchingIsDisconnected() {
        #expect(SensorConnection.searching.next(after: .removed) == .disconnected)
    }
}
