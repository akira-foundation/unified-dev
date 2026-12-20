import Foundation
import Testing
@testable import Core

@Suite("A shipped licence read as formatted text")
struct AcknowledgementLicenceTests {
    private static func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func lines(of blocks: [LicenceBlock]) -> [String] {
        blocks.flatMap { $0.text.components(separatedBy: .newlines) }
    }

    @Test("the HighlighterSwift licence loses its markdown and keeps its words")
    func highlighterSwift() throws {
        let blocks = Acknowledgements.blocks(ofLicence: try Self.fixture("highlighterswift-licence.md"))
        let lines = Self.lines(of: blocks)

        #expect(!lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") })
        #expect(!blocks.contains { $0.text.contains("](") || $0.text.contains("[MIT") })
        #expect(!lines.contains("---"))
        #expect(blocks.first == .heading(level: 1, text: "HighighterSwift"))
        #expect(blocks.contains(.heading(level: 3, text: "MIT Licence")))
        #expect(blocks.contains(.heading(level: 3, text: "BSD 3-Clause Licence")))
        #expect(lines.contains("Copyright \u{00A9} 2026, Tony Smith (@smittytone) \u{2014} MIT Licence"))
        #expect(lines.contains { $0.hasSuffix("Josh Goebel and Other Contributors \u{2014} BSD 3-Clause Licence") })
    }

    @Test("an anchor inside the licence is reduced to its words, not left as a dead link")
    func anchorsAreNotLinks() throws {
        let blocks = Acknowledgements.blocks(ofLicence: try Self.fixture("highlighterswift-licence.md"))

        #expect(blocks.allSatisfy { $0.links.isEmpty })
    }

    @Test("the three copyright lines stay three lines, and the bullets become items")
    func linesAndItems() throws {
        let blocks = Acknowledgements.blocks(ofLicence: try Self.fixture("highlighterswift-licence.md"))
        let copyright = try #require(blocks.first { $0.text.hasPrefix("Copyright") })
        let items = blocks.filter { if case .item = $0 { true } else { false } }

        #expect(copyright.text.components(separatedBy: "\n").count == 3)
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.text.hasPrefix("Redistributions") || $0.text.hasPrefix("Neither") })
    }

    @Test("a link to a web page stays a link, with its words")
    func webLinksStay() throws {
        let blocks = Acknowledgements.blocks(ofLicence: "# Name\n\nSee [the site](https://example.com/licence) for more.")
        let paragraph = try #require(blocks.last)

        #expect(paragraph.text == "See the site for more.")
        #expect(paragraph.links == [URL(string: "https://example.com/licence")!])
    }

    @Test("a plain text licence is left exactly as it was written")
    func plainTextIsUntouched() throws {
        let text = try Self.fixture("swiftterm-licence.txt")
        let blocks = Acknowledgements.blocks(ofLicence: text)

        #expect(blocks == [.paragraph(AttributedString(text))])
        #expect(blocks.map(\.text) == [text])
    }

    @Test("a plain text licence with a heading line keeps every other line as written")
    func plainTextHeadingOnly() throws {
        let text = try Self.fixture("swift-argument-parser-licence.txt")
        let blocks = Acknowledgements.blocks(ofLicence: text)
        let exception = "Runtime Library Exception to the Apache 2.0 License:"
        let original = text.components(separatedBy: .newlines).filter { !$0.hasPrefix("##") }
        let kept = Self.lines(of: blocks).filter { $0 != exception }

        #expect(blocks.contains(.heading(level: 2, text: exception)))
        #expect(!Self.lines(of: blocks).contains { $0.hasPrefix("#") })
        #expect(kept.filter { !$0.isEmpty } == original.filter { !$0.isEmpty })
        #expect(Self.lines(of: blocks).contains { $0.hasPrefix("    As an exception, if you use this Software") })
    }

    @Test("a rule written with spaces is a rule, not an item")
    func spacedRuleIsNotAnItem() {
        let blocks = Acknowledgements.blocks(ofLicence: "# Name\n\nFirst.\n\n* * *\n\nSecond.")

        #expect(blocks.map(\.text) == ["Name", "First.", "Second."])
    }

    @Test("a licence that is not shipped has nothing to show")
    func noLicenceNoBlocks() {
        let package = Acknowledgement(name: "x", version: nil, page: nil, licence: nil)

        #expect(package.licenceBlocks.isEmpty)
    }
}
