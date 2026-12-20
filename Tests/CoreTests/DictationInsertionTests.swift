import Foundation
import Testing
@testable import Core

@Suite("Dictation insertion")
struct DictationInsertionTests {
    @Test("the first words go in at the caret, spaced from the text around them")
    func firstWords() {
        let result = DictationInsertion.writing("fix it", into: "Please now", replacing: nil, caret: 6)
        #expect(result.text == "Please fix it now")
        #expect(result.caret == 13)
        #expect(result.heardRange == NSRange(location: 7, length: 6))
    }

    @Test("a later reading replaces the earlier one in place")
    func laterReading() {
        let first = DictationInsertion.writing("fix", into: "Please now", replacing: nil, caret: 6)
        let second = DictationInsertion.writing(
            "fix the bug", into: first.text, replacing: first.heardRange, caret: first.caret
        )
        #expect(second.text == "Please fix the bug now")
        #expect(second.heardRange == NSRange(location: 7, length: 11))
    }

    @Test("an empty draft takes the words as they are")
    func emptyDraft() {
        let result = DictationInsertion.writing("Hello", into: "", replacing: nil, caret: 0)
        #expect(result.text == "Hello")
        #expect(result.caret == 5)
    }

    @Test("a range left past the end of a shortened draft is clamped")
    func staleRange() {
        let result = DictationInsertion.writing(
            "Hi", into: "Hey", replacing: NSRange(location: 2, length: 10), caret: 3
        )
        #expect(result.text == "He Hi")
    }
}
