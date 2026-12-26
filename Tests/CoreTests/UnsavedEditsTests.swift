import Testing
@testable import Core

@Suite("Unsaved edits hold a discard back in one sentence")
struct UnsavedEditsTests {
    @Test("the hunk's refusal is the sentence the diff's own editor shows")
    func oneSentence() {
        let file = ChangedFile(path: "src/hull.txt", change: .modified)
        let refused = HunkDiscard.availability(
            file: file, ignoringWhitespace: false, blocker: nil, hasUnsavedEdits: true
        )

        #expect(refused == .disabled("hull.txt has unsaved edits. Save or discard them first."))
        #expect(UnsavedEdits.refusal(filename: file.filename)
            == "hull.txt has unsaved edits. Save or discard them first.")
    }
}
