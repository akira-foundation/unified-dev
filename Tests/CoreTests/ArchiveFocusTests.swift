import Testing
@testable import Core

@Suite("The keyboard after a refused archive")
struct ArchiveFocusTests {
    private func next(
        shieldHeldIt: Bool = true, isUnclaimed: Bool = true,
        anotherShieldStands: Bool = false, holderIsInWindow: Bool = true
    ) -> ArchiveFocus.Next {
        ArchiveFocus.next(
            shieldHeldIt: shieldHeldIt, isUnclaimed: isUnclaimed,
            anotherShieldStands: anotherShieldStands, holderIsInWindow: holderIsInWindow
        )
    }

    @Test func goesBackToWhatHeldItBeforeTheArchive() {
        #expect(next() == .previousHolder)
    }

    @Test func staysHeldWhenThePaneClosesWhileTheArchiveStillRuns() {
        #expect(next(anotherShieldStands: true) == .otherShield)
    }

    @Test func staysWhereTheOwnerMovedItDuringTheArchive() {
        #expect(next(shieldHeldIt: false) == .unchanged)
        #expect(next(shieldHeldIt: false, anotherShieldStands: true) == .unchanged)
    }

    @Test func staysWithWhateverTookItAsTheShieldLeft() {
        #expect(next(isUnclaimed: false) == .unchanged)
    }

    @Test func isNotGivenToAViewTheFinishedArchiveTookAway() {
        #expect(next(holderIsInWindow: false) == .unchanged)
    }
}
