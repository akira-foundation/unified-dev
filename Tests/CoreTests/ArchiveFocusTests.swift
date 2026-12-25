import Testing
@testable import Core

@Suite("The keyboard after a refused archive")
struct ArchiveFocusTests {
    @Test func goesBackToWhatHeldItBeforeTheArchive() {
        #expect(ArchiveFocus.returnsKeyboard(shieldHeldIt: true, isUnclaimed: true, ownerIsInWindow: true))
    }

    @Test func staysWhereTheOwnerMovedItDuringTheArchive() {
        #expect(!ArchiveFocus.returnsKeyboard(shieldHeldIt: false, isUnclaimed: true, ownerIsInWindow: true))
    }

    @Test func staysWithWhateverTookItAsTheShieldLeft() {
        #expect(!ArchiveFocus.returnsKeyboard(shieldHeldIt: true, isUnclaimed: false, ownerIsInWindow: true))
    }

    @Test func isNotGivenToAViewTheFinishedArchiveTookAway() {
        #expect(!ArchiveFocus.returnsKeyboard(shieldHeldIt: true, isUnclaimed: true, ownerIsInWindow: false))
    }
}
