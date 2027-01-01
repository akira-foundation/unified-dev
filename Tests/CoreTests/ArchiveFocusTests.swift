import Foundation
import Testing
@testable import Core

@Suite("The keyboard after a refused archive")
struct ArchiveFocusTests {
    private func next(
        isUnclaimed: Bool = true, anotherShieldStands: Bool = false, holderIsInWindow: Bool = true
    ) -> ArchiveFocus.Next {
        ArchiveFocus.next(
            isUnclaimed: isUnclaimed, anotherShieldStands: anotherShieldStands, holderIsInWindow: holderIsInWindow
        )
    }

    @Test func goesBackToWhatHeldItBeforeTheArchive() {
        #expect(next() == .previousHolder)
    }

    @Test func staysHeldWhenThePaneClosesWhileTheArchiveStillRuns() {
        #expect(next(anotherShieldStands: true) == .otherShield)
    }

    @Test func staysWithWhateverHasItByThen() {
        #expect(next(isUnclaimed: false) == .unchanged)
        #expect(next(isUnclaimed: false, anotherShieldStands: true) == .unchanged)
    }

    @Test func isNotGivenToAViewTheFinishedArchiveTookAway() {
        #expect(next(holderIsInWindow: false) == .unchanged)
    }

    @Test func aPaneStaysEnabledUntilItsShieldKnowsWhatHeldTheKeyboard() {
        #expect(!ArchiveFocus.disablesPane(isArchiving: true, shieldHasTakenKeyboard: false))
        #expect(ArchiveFocus.disablesPane(isArchiving: true, shieldHasTakenKeyboard: true))
        #expect(!ArchiveFocus.disablesPane(isArchiving: false, shieldHasTakenKeyboard: true))
    }

    @Test func theCursorGoesBackWhereItWas() {
        #expect(ArchiveFocus.selection(NSRange(location: 4, length: 0), inTextOfLength: 9)
            == NSRange(location: 4, length: 0))
        #expect(ArchiveFocus.selection(NSRange(location: 2, length: 7), inTextOfLength: 9)
            == NSRange(location: 2, length: 7))
    }

    @Test func aCursorTheTextNoLongerReachesIsForgotten() {
        #expect(ArchiveFocus.selection(NSRange(location: 4, length: 6), inTextOfLength: 9) == nil)
        #expect(ArchiveFocus.selection(NSRange(location: NSNotFound, length: 0), inTextOfLength: 9) == nil)
        #expect(ArchiveFocus.selection(nil, inTextOfLength: 9) == nil)
    }
}
