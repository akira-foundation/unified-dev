import Foundation

extension SettingsDocument {
    mutating func openInlineTables(along path: [String]) {
        let table = Array(path.dropLast())
        for _ in table.indices {
            guard openOneInlineTable(under: table) else { return }
        }
    }

    mutating func removeEverything(under path: [String]) -> Bool {
        let removed = removeHeaders(under: path)
        if !hasAssignment(under: path) { openInlineTables(along: path) }
        var hasRemovedKeys = false
        while let found = Self.assignments(in: lines.texts).last(where: { $0.full.starts(with: path) }) {
            lines.replace(found.lines, with: [])
            hasRemovedKeys = true
        }
        return removed || hasRemovedKeys
    }

    private func hasAssignment(under path: [String]) -> Bool {
        Self.assignments(in: lines.texts).contains { $0.full.starts(with: path) }
    }

    private mutating func removeHeaders(under path: [String]) -> Bool {
        var hasRemoved = false
        while true {
            let texts = lines.texts
            let outline = TOMLScan.outline(texts)
            guard let header = outline.headers.last(where: { !$0.isArray && $0.path.starts(with: path) })
            else { return hasRemoved }
            let next = outline.headers.first { $0.index > header.index }?.index ?? texts.count
            let owned = outline.assignments.last { (header.index..<next).contains($0.lines.lowerBound) }
            let start = owned?.lines.upperBound ?? header.index + 1
            let end = texts[start..<next].firstIndex(where: Self.isComment) ?? next
            lines.replace(header.index..<end, with: [])
            hasRemoved = true
        }
    }

    mutating func addDottedKey(_ rendered: String, at path: [String]) -> Bool {
        let table = Array(path.dropLast())
        let texts = lines.texts
        guard !TOMLScan.outline(texts).headers.contains(where: { $0.path == table }) else { return false }
        let sibling = Self.assignments(in: texts).last {
            $0.table.count < table.count && $0.full.count > table.count && $0.full.starts(with: table)
        }
        guard let sibling else { return false }
        let line = "\(sibling.indent)\(Self.written(path.dropFirst(sibling.table.count))) = \(rendered)"
        let end = sibling.lines.upperBound
        lines.replace(end..<end, with: line.components(separatedBy: "\n"))
        return true
    }

    private mutating func openOneInlineTable(under table: [String]) -> Bool {
        let texts = lines.texts
        let headers = Set(TOMLScan.outline(texts).headers.map(\.path))
        for assignment in Self.assignments(in: texts) {
            let full = assignment.full
            guard table.starts(with: full), !headers.contains(full),
                  let entries = TOML.inlineEntries(in: assignment.source.value)
            else { continue }
            lines.replace(assignment.lines, with: [])
            let rest = lines.texts
            let gap = rest.last.map(Self.isBlank) ?? true ? [] : [""]
            let comment = assignment.source.tail.trimmingCharacters(in: .whitespaces)
            let opened = (comment.isEmpty ? [] : [comment]) + ["[" + Self.written(full) + "]"]
                + entries.flatMap { $0.components(separatedBy: "\n") }
            lines.replace(rest.count..<rest.count, with: gap + opened)
            return true
        }
        return false
    }

    private struct Assignment {
        var lines: Range<Int>
        var table: [String]
        var full: [String]
        var source: TOMLAssignmentSource
        var indent: String { String(source.head.prefix { $0 == " " || $0 == "\t" }) }
    }

    private static func assignments(in lines: [String]) -> [Assignment] {
        let outline = TOMLScan.outline(lines)
        return outline.assignments.compactMap { found in
            let header = outline.headers.last { $0.index < found.lines.lowerBound }
            guard header?.isArray != true else { return nil }
            let table = header?.path ?? []
            return Assignment(lines: found.lines, table: table, full: table + found.path, source: found.source)
        }
    }
}
