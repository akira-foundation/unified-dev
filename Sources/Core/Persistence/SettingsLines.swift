import Foundation

struct SettingsLines: Sendable, Equatable {
    private struct Line: Sendable {
        var text: String
        var ending: String
    }

    private static let byteOrderMark: Unicode.Scalar = "\u{FEFF}"

    private var lines: [Line] = []
    private let hasByteOrderMark: Bool
    private let endsOpen: Bool
    let newline: String

    init(_ text: String) {
        let scalars = text.unicodeScalars
        hasByteOrderMark = scalars.first == Self.byteOrderMark
        endsOpen = scalars.last.map { $0 != "\n" } ?? false
        var current = String.UnicodeScalarView()
        for scalar in scalars.dropFirst(hasByteOrderMark ? 1 : 0) {
            guard scalar == "\n" else {
                current.append(scalar)
                continue
            }
            let returns = current.last == "\r"
            if returns { current.removeLast() }
            lines.append(Line(text: String(current), ending: returns ? "\r\n" : "\n"))
            current = String.UnicodeScalarView()
        }
        newline = lines.first?.ending ?? "\n"
        if !current.isEmpty { lines.append(Line(text: String(current), ending: newline)) }
    }

    static func == (left: SettingsLines, right: SettingsLines) -> Bool {
        left.text.utf8.elementsEqual(right.text.utf8)
    }

    var texts: [String] { lines.map(\.text) }

    var content: String {
        guard endsOpen, let last = lines.last else { return lines.map { $0.text + $0.ending }.joined() }
        return lines.dropLast().map { $0.text + $0.ending }.joined() + last.text
    }

    var text: String { (hasByteOrderMark ? String(Self.byteOrderMark) : "") + content }

    var hasStrayCarriageReturn: Bool {
        lines.contains { $0.text.unicodeScalars.contains("\r") }
    }

    mutating func replace(_ range: Range<Int>, with texts: [String]) {
        var replacement = texts.map { Line(text: $0, ending: newline) }
        if let last = replacement.indices.last, !range.isEmpty {
            replacement[last].ending = lines[range.upperBound - 1].ending
        }
        lines.replaceSubrange(range, with: replacement)
    }
}
