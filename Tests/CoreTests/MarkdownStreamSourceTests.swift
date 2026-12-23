import Foundation
import Testing
@testable import Core

@Suite("Where a streamed reply's settled source ends, in the bytes it was sent")
struct MarkdownStreamSourceTests {
    @Test("the settled source runs through the line breaks it covers", arguments: [
        ("one\ntwo\nthree", 2, "one\ntwo\n"),
        ("one\r\ntwo\r\nthree", 1, "one\r\n"),
        ("one\rtwo\r\nthree", 2, "one\rtwo\r\n"),
        ("café\n\n🎉 next", 2, "café\n\n"),
        ("one\ntwo", 0, ""),
    ])
    func prefixThroughBreaks(_ source: String, _ lines: Int, _ expected: String) {
        #expect(MarkdownStreamSource.prefix(of: source, lines: lines) == expected)
    }

    @Test("a reply that grows from its settled source continues it")
    func growingReplyContinues() {
        #expect(MarkdownStreamSource.continues("One\n\nTwo grows", settled: "One\n\n"))
        #expect(MarkdownStreamSource.continues("anything", settled: ""))
    }

    @Test("a reply that no longer starts with its settled source does not continue it")
    func rewrittenReplyStartsOver() {
        #expect(!MarkdownStreamSource.continues("Uno\n\nTwo", settled: "One\n\n"))
        #expect(!MarkdownStreamSource.continues("One", settled: "One\n\n"))
    }

    @Test("a settled carriage return followed by a line feed would split one break in two, so it starts over")
    func carriageReturnThenLineFeed() {
        #expect(!MarkdownStreamSource.continues("One\r\nTwo", settled: "One\r"))
        #expect(MarkdownStreamSource.continues("One\rTwo", settled: "One\r"))
    }

    @Test("the byte comparison respects characters outside ASCII")
    func nonASCIIPrefix() {
        #expect(MarkdownStreamSource.startsWith("résumé\n\nnext", "résumé\n\n"))
        #expect(!MarkdownStreamSource.startsWith("re\u{301}sume\u{301}\n\nnext", "résumé\n\n"))
    }
}
