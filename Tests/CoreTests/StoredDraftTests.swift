import Testing
@testable import Core

@Suite("A stored draft meeting what was typed while it was read")
struct StoredDraftTests {
    @Test("Text typed while a chat with no stored draft loads is kept")
    func keepsTextTypedOverNothing() {
        #expect(StoredDraft.settled("", typed: "Typed while loading ") == "Typed while loading ")
    }

    @Test("Text typed while an older draft loads keeps both, with the typed text first so the caret stays in it")
    func keepsBothTexts() {
        #expect(StoredDraft.settled("An older draft", typed: "Typed first") == "Typed first\n\nAn older draft")
    }

    @Test("The stored draft keeps its indentation and its ending beside typed text")
    func keepsTheStoredDraftVerbatim() {
        #expect(StoredDraft.settled("    let x = 1\n", typed: "Why\n") == "Why\n\n    let x = 1\n")
    }

    @Test("An untouched composer takes the stored draft exactly as it was saved")
    func takesTheStoredDraft() {
        #expect(StoredDraft.settled("  `notes.md` \n", typed: "") == "  `notes.md` \n")
        #expect(StoredDraft.settled("", typed: "").isEmpty)
    }

    @Test("Text typed and deleted again before the stored draft arrives does not discard it")
    func deletingWhatWasTypedKeepsTheStoredDraft() {
        #expect(StoredDraft.settled("An older draft", typed: "") == "An older draft")
        #expect(StoredDraft.settled("An older draft", typed: " \n") == "An older draft")
    }

    @Test("Text put in the composer and already saved is not written twice")
    func doesNotRepeatASavedText() {
        #expect(StoredDraft.settled("From a quick prompt", typed: "From a quick prompt") == "From a quick prompt")
    }

    @Test("A rewind puts its message after an untouched draft")
    func rewindRestoresTheMessage() {
        let restored = "Half typed\n\nMake the title red"
        #expect(StoredDraft.settled(restored, over: "Half typed", typed: "Half typed") == restored)
        #expect(StoredDraft.settled("Make the title red", over: "", typed: "") == "Make the title red")
    }

    @Test("Text typed during a rewind is kept beside the message it restores, and neither is repeated")
    func rewindKeepsTextTypedMeanwhile() {
        let settled = StoredDraft.settled(
            "Half typed\n\nMake the title red", over: "Half typed", typed: "Half typed and finished"
        )
        #expect(settled == "Half typed and finished\n\nMake the title red")
    }

    @Test("A draft deleted during a rewind stays deleted and the rewound message still comes back")
    func rewindAfterDeletingTheDraft() {
        let settled = StoredDraft.settled("Half typed\n\nMake the title red", over: "Half typed", typed: "")
        #expect(settled == "Make the title red")
    }

    @Test("A rewind that restores no message leaves the composer as the owner has it")
    func rewindWithNothingToRestore() {
        #expect(StoredDraft.settled("Half typed", over: "Half typed", typed: "Half") == "Half")
        #expect(StoredDraft.settled("Half typed", over: "Half typed", typed: "").isEmpty)
    }

    @Test("A stored draft that no longer starts with the earlier text is kept whole")
    func keepsAStoredDraftItCannotCompare() {
        #expect(StoredDraft.settled("Another draft", over: "Half typed", typed: "Mine") == "Mine\n\nAnother draft")
    }
}
