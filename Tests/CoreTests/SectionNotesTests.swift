import Testing
@testable import Core

@Suite("Section notes")
struct SectionNotesTests {
    @Test func notesInTheCardKeepTheirOrderAndDropTheAbsentOnes() {
        let first = SectionNote("First", tone: .secondary)
        let second = SectionNote("Second", tone: .negative)

        let notes = SectionNotes.inCard([first, nil, second])

        #expect(notes.rows == [first, second])
    }

    @Test(arguments: ["", "   ", "\n"])
    func blankTextIsNotARow(blank: String) {
        #expect(SectionNotes.inCard([SectionNote(blank, tone: .negative)]) == .none)
    }

    @Test func anAgentAccountFailureIsANegativeRowInsideTheCard() {
        let notes = SectionNotes.agentAccount(failure: "Could not save the account: database is locked")

        #expect(notes.rows == [SectionNote("Could not save the account: database is locked", tone: .negative)])
    }

    @Test(arguments: [nil, "", "  \n"] as [String?])
    func noAgentAccountFailureLeavesTheCardWithoutNotes(failure: String?) {
        #expect(SectionNotes.agentAccount(failure: failure) == .none)
    }

    @Test(arguments: [ProfileDeletionRefused.initial, .hasProjects(count: 1), .hasProjects(count: 3)])
    func aDeletionRefusalIsASecondaryRowUnderTheDeleteButton(refusal: ProfileDeletionRefused) {
        let notes = SectionNotes.profileDeletion(refusal: refusal.sentence)

        #expect(notes.rows == [SectionNote(refusal.sentence, tone: .secondary)])
    }

    @Test(arguments: [nil, "", "  \n"] as [String?])
    func aProfileThatCanBeDeletedHasNoNoteUnderTheButton(refusal: String?) {
        #expect(SectionNotes.profileDeletion(refusal: refusal) == .none)
    }
}
