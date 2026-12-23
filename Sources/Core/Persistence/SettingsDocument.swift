import Foundation

public enum TOMLLiteral: Sendable, Hashable {
    case string(String)
    case boolean(Bool)
    case strings([String])
}

public struct SettingsDocument: Sendable, Equatable {
    var lines: SettingsLines
    public private(set) var exists: Bool
    public private(set) var refusal: SettingsWriteRefusal?

    public init(text: String, exists: Bool = true) {
        lines = SettingsLines(text)
        self.exists = exists
    }

    public init(contentsOf path: String) {
        if let bytes = FileManager.default.contents(atPath: path), let text = String(validating: bytes, as: UTF8.self) {
            self.init(text: text, exists: true)
            return
        }
        self.init(text: "", exists: FileManager.default.fileExists(atPath: path))
        if exists { refusal = .unreadable }
    }

    public var text: String { lines.text }

    public var isEmpty: Bool {
        lines.texts.allSatisfy(Self.isBlank)
    }

    public mutating func set(_ value: TOMLLiteral, at path: [String]) {
        guard !path.isEmpty else { return }
        let rendered = Self.render(value, onOneLine: lines.newline != "\n")
        apply(at: path, writing: rendered) { $0.write(rendered, at: path) }
    }

    public mutating func remove(at path: [String]) {
        guard !path.isEmpty else { return }
        apply(at: path, leaving: { $0 == nil || $0?.tableValue != nil }) { document in
            if document.locate(path) == nil { document.openInlineTables(along: path) }
            guard let found = document.locate(path) else { return false }
            document.lines.replace(found.lines, with: [])
            return true
        }
    }

    public mutating func removeTable(at path: [String]) {
        guard !path.isEmpty else { return }
        apply(at: path, leaving: { $0 == nil }) { $0.removeEverything(under: path) }
    }

    public func value(at path: [String]) -> TOMLValue? {
        (try? TOML.parse(lines.content))?.value(at: path)
    }

    private mutating func apply(
        at path: [String], writing rendered: String? = nil,
        leaving isExpected: (TOMLValue?) -> Bool = { _ in true }, _ change: (inout SettingsDocument) -> Bool
    ) {
        guard refusal == nil else { return }
        refusal = SettingsEditCheck.refusal(reading: lines)
        guard refusal == nil else { return }
        if let array = arrayOfTables(holding: path) {
            if rendered != nil || value(at: path) != nil { refusal = .arrayOfTables(array) }
            return
        }
        var edited = self
        let isChanged = change(&edited) && edited.lines != lines
        guard isExpected((isChanged ? edited : self).value(at: path)) else {
            refusal = .unsafe(path)
            return
        }
        guard isChanged else { return }
        if let objection = SettingsEditCheck.refusal(
            before: lines, after: edited.lines, path: path, writing: rendered
        ) {
            refusal = objection
            return
        }
        self = edited
    }

    private mutating func write(_ rendered: String, at path: [String]) -> Bool {
        if locate(path) == nil { openInlineTables(along: path) }
        if let found = locate(path) {
            let replacement = found.source.head + rendered + found.source.tail
            lines.replace(found.lines, with: replacement.components(separatedBy: "\n"))
            return true
        }
        if !addDottedKey(rendered, at: path) {
            insert(key: path.last!, rendered: rendered, inTable: Array(path.dropLast()))
        }
        return true
    }

    public func write(to path: String) throws {
        if let refusal { throw refusal.naming(path) }
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        let target = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        try text.write(to: target, atomically: true, encoding: .utf8)
    }

    static func render(_ value: TOMLLiteral, onOneLine: Bool = false) -> String {
        switch value {
        case .boolean(let flag):
            return flag ? "true" : "false"
        case .strings(let items):
            return "[" + items.map { quoted($0) }.joined(separator: ", ") + "]"
        case .string(let text):
            let scalars = text.unicodeScalars
            guard !onOneLine, scalars.contains("\n"), !scalars.contains(where: needsEscape) else { return quoted(text) }
            if !text.contains("'''") {
                return "'''\n\(text)\n'''"
            }
            return "\"\"\"\n\(escaped(text))\n\"\"\""
        }
    }

    private static func quoted(_ text: String) -> String {
        let scalars = text.unicodeScalars
        if text.contains("\\"), !text.contains("'"), !scalars.contains("\n"), !scalars.contains(where: needsEscape) {
            return "'\(text)'"
        }
        return "\"\(escaped(text, newline: "\\n"))\""
    }

    private static func needsEscape(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value < 0x20 && scalar != "\t" && scalar != "\n") || scalar.value == 0x7F
    }

    private static func escaped(_ text: String, newline: String = "\n") -> String {
        text.unicodeScalars.reduce(into: "") { result, scalar in
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += newline
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            case _ where needsEscape(scalar): result += String(format: "\\u%04X", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
    }

    private func arrayOfTables(holding path: [String]) -> [String]? {
        TOMLScan.outline(lines.texts).headers.first { $0.isArray && path.starts(with: $0.path) }?.path
    }

    private func locate(_ path: [String]) -> TOMLScan.Assignment? {
        for split in stride(from: path.count - 1, through: 0, by: -1) {
            let table = Array(path.prefix(split))
            let key = Array(path.dropFirst(split))
            guard let range = tableRange(table) else { continue }
            let assignments = TOMLScan.outline(lines.texts).assignments
            if let found = assignments.first(where: { range.contains($0.lines.lowerBound) && $0.path == key }) {
                return found
            }
        }
        return nil
    }

    private func headerIndex(_ table: [String]) -> Int? {
        guard !table.isEmpty else { return nil }
        return TOMLScan.outline(lines.texts).headers.first { !$0.isArray && $0.path == table }?.index
    }

    private func tableRange(_ table: [String]) -> Range<Int>? {
        var start = 0
        if !table.isEmpty {
            guard let header = headerIndex(table) else { return nil }
            start = header + 1
        }
        let texts = lines.texts
        let end = TOMLScan.outline(texts).headers.first { $0.index >= start }?.index ?? texts.count
        return start..<end
    }

    private mutating func insert(key: String, rendered: String, inTable table: [String]) {
        let line = "\(Self.written([key])) = \(rendered)".components(separatedBy: "\n")
        let texts = lines.texts

        if let range = tableRange(table) {
            let written = TOMLScan.outline(texts).assignments.last { range.contains($0.lines.lowerBound) }
            let start = written?.lines.upperBound ?? range.lowerBound
            var insertion = range.upperBound
            if insertion < texts.count {
                while insertion > start, Self.isComment(texts[insertion - 1]) { insertion -= 1 }
            }
            while insertion > start, Self.isBlank(texts[insertion - 1]) { insertion -= 1 }
            lines.replace(insertion..<insertion, with: line)
            return
        }

        let gap = texts.last.map(Self.isBlank) ?? true ? [] : [""]
        lines.replace(texts.count..<texts.count, with: gap + ["[" + Self.written(table) + "]"] + line)
    }

    static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func isComment(_ line: String) -> Bool {
        line.unicodeScalars.first { $0 != " " && $0 != "\t" } == "#"
    }

    static func written(_ key: some Sequence<String>) -> String {
        key.map { needsQuoting($0) ? "\"\(escaped($0, newline: "\\n"))\"" : $0 }.joined(separator: ".")
    }

    private static func needsQuoting(_ key: String) -> Bool {
        key.isEmpty || key.unicodeScalars.contains { scalar in
            !scalar.isASCII || !(scalar.properties.isAlphabetic || scalar.properties.numericType != nil
                || scalar == "_" || scalar == "-")
        }
    }
}
