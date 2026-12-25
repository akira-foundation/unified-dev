import Testing
@testable import Core

@Suite("Text recognised in a photograph")
struct RecognisedTextTests {
    @Test(arguments: [
        ("Copy Branch Name", "COPY BRANCH\nNAME"),
        ("Bill", "B1II"),
        ("Bob", "B0B."),
    ])
    func whatAReaderConfusesComparesEqual(_ written: String, _ read: String) {
        #expect(RecognisedText.comparable(written) == RecognisedText.comparable(read))
    }

    @Test func differentWordsDoNotCompareEqual() {
        #expect(RecognisedText.comparable("Copy Branch Name") != RecognisedText.comparable("Copy Branch"))
    }
}
