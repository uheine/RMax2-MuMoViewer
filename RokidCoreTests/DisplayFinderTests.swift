import Testing
import CoreGraphics
@testable import RokidCore

struct DisplayFinderTests {
    @Test func findsRokidByName() {
        let list: [(id: CGDirectDisplayID, name: String)] = [(1, "Color LCD"), (7, "Rokid Max 2"), (3, "HP E24i G4")]
        #expect(DisplayFinder.rokidScreen(in: list) == 7)
    }

    @Test func returnsNilWithoutRokid() {
        let list: [(id: CGDirectDisplayID, name: String)] = [(1, "Color LCD"), (3, "HP E24i G4")]
        #expect(DisplayFinder.rokidScreen(in: list) == nil)
    }
}
