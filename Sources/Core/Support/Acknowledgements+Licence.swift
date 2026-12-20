import Foundation

public enum LicenceBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(AttributedString)
    case item(AttributedString)

    public var text: String {
        switch self {
        case .heading(_, let text): text
        case .paragraph(let text), .item(let text): String(text.characters)
        }
    }

    public var links: [URL] {
        switch self {
        case .heading: []
        case .paragraph(let text), .item(let text): text.runs.compactMap(\.link)
        }
    }
}

extension Acknowledgement {
    public var licenceBlocks: [LicenceBlock] {
        licence.map(Acknowledgements.blocks(ofLicence:)) ?? []
    }
}

extension Acknowledgements {
    private static let linkSchemes: Set<String> = ["http", "https", "mailto"]
    private static let ruleCharacters: Set<Character> = ["-", "*", "_"]
    private static let itemMarkers = ["* ", "- ", "+ "]

    public static func blocks(ofLicence text: String) -> [LicenceBlock] {
        let lines = text.components(separatedBy: .newlines)
        guard isMarkdown(lines: lines, text: text) else { return plainBlocks(lines: lines, text: text) }
        var blocks: [LicenceBlock] = []
        var paragraph: [String] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let standalone = block(for: line)
            let breaks = line.isEmpty || isRule(line) || standalone != nil
            if breaks, !paragraph.isEmpty {
                blocks.append(.paragraph(inline(paragraph.joined(separator: "\n"))))
                paragraph = []
            }
            if let standalone {
                blocks.append(standalone)
                continue
            }
            if !line.isEmpty, !isRule(line) { paragraph.append(line) }
        }
        if !paragraph.isEmpty { blocks.append(.paragraph(inline(paragraph.joined(separator: "\n")))) }
        return blocks
    }

    private static func isMarkdown(lines: [String], text: String) -> Bool {
        let first = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return text.contains("](") || first.flatMap(heading(in:)) != nil
    }

    private static func plainBlocks(lines: [String], text: String) -> [LicenceBlock] {
        guard lines.contains(where: { heading(in: $0) != nil }) else { return [.paragraph(AttributedString(text))] }
        var blocks: [LicenceBlock] = []
        var chunk: [String] = []
        for line in lines {
            guard let heading = heading(in: line) else {
                chunk.append(line)
                continue
            }
            blocks += verbatim(chunk)
            chunk = []
            blocks.append(.heading(level: heading.level, text: heading.text))
        }
        return blocks + verbatim(chunk)
    }

    private static func verbatim(_ lines: [String]) -> [LicenceBlock] {
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        return text.isEmpty ? [] : [.paragraph(AttributedString(text))]
    }

    private static func block(for line: String) -> LicenceBlock? {
        guard !isRule(line) else { return nil }
        if let heading = heading(in: line) {
            return .heading(level: heading.level, text: String(inline(heading.text).characters))
        }
        return item(in: line).map { .item(inline($0)) }
    }

    private static func heading(in line: String) -> (level: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let level = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(level), trimmed.dropFirst(level).first == " " else { return nil }
        var text = trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        return (level, text.trimmingCharacters(in: .whitespaces))
    }

    private static func item(in line: String) -> String? {
        guard let marker = itemMarkers.first(where: line.hasPrefix) else { return nil }
        return String(line.dropFirst(marker.count))
    }

    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, ruleCharacters.contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    private static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var parsed = try? AttributedString(markdown: text, options: options) else {
            return AttributedString(text)
        }
        let anchors = parsed.runs.compactMap { run in
            run.link.flatMap { linkSchemes.contains($0.scheme?.lowercased() ?? "") ? nil : run.range }
        }
        for range in anchors {
            parsed[range].link = nil
        }
        return parsed
    }
}
