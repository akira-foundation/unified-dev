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
}
