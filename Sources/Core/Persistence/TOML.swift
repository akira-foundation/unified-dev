import Foundation

public indirect enum TOMLValue: Sendable, Equatable {
    case string(String)
    case integer(Int)
    case double(Double)
    case boolean(Bool)
    case array([TOMLValue])
    case table([String: TOMLValue])

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .integer(let value): value
        case .double(let value): Int(value)
        default: nil
        }
    }

    public var boolValue: Bool? {
        if case .boolean(let value) = self { return value }
        return nil
    }

    public var arrayValue: [TOMLValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var tableValue: [String: TOMLValue]? {
        if case .table(let value) = self { return value }
        return nil
    }

    public var stringArray: [String]? {
        arrayValue?.compactMap(\.stringValue)
    }

    func value(at path: [String]) -> TOMLValue? {
        path.reduce(self as TOMLValue?) { $0?.tableValue?[$1] }
    }

    public subscript(path: String) -> TOMLValue? {
        var current: TOMLValue? = self
        for component in path.components(separatedBy: ".") {
            guard let table = current?.tableValue else { return nil }
            current = table[component]
        }
        return current
    }
}

struct TOMLAssignmentSource: Sendable, Equatable {
    var head: String
    var value: String
    var tail: String
}

enum TOMLStatement: Sendable, Equatable {
    case table([String])
    case arrayElement([String])
    case key(table: [String], path: [String])
}

public struct TOMLOutline: Sendable, Equatable {
    private(set) var statements: [TOMLStatement] = []
    fileprivate var order: [[String]: [String]] = [:]
    fileprivate var lines: [[String]: Int] = [:]

    public init() {}

    public func keys(of table: [String: TOMLValue], at path: [String]) -> [String] {
        let recorded = (order[path] ?? []).filter { table[$0] != nil }
        let known = Set(recorded)
        return recorded + table.keys.filter { !known.contains($0) }.sorted()
    }

    public func line(of path: [String]) -> Int? {
        lines[path]
    }

    fileprivate mutating func note(_ statement: TOMLStatement, at path: [String], line: Int) {
        statements.append(statement)
        for depth in path.indices {
            let parent = Array(path.prefix(depth))
            let prefix = Array(path.prefix(depth + 1))
            if lines[prefix] == nil {
                lines[prefix] = line
                order[parent, default: []].append(path[depth])
            }
        }
    }
}

public struct TOMLDocument: Sendable, Equatable {
    public let value: TOMLValue
    public let outline: TOMLOutline
}

public struct TOMLError: Error, CustomStringConvertible {
    public let message: String
    public let line: Int
    public var description: String { "TOML line \(line): \(message)" }
}

public enum TOML {
    public static func parse(_ source: String) throws -> TOMLValue {
        try parseOutlined(source).value
    }

    public static func parse(contentsOf path: String) throws -> TOMLValue? {
        try parseOutlined(contentsOf: path)?.value
    }

    public static func parseOutlined(_ source: String) throws -> TOMLDocument {
        var parser = Parser(source: Array(source.unicodeScalars))
        let value = try parser.parse()
        return TOMLDocument(value: value, outline: parser.outline)
    }

    public static func parseOutlined(contentsOf path: String) throws -> TOMLDocument? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return try parseOutlined(String(contentsOfFile: path, encoding: .utf8))
    }

    static func header(in line: String) -> (path: [String], isArray: Bool)? {
        var parser = Parser(source: Array(line.unicodeScalars))
        parser.skipInlineWhitespace()
        return try? parser.parseHeader()
    }

    static func assignedKey(in line: String) -> [String]? {
        var parser = Parser(source: Array(line.unicodeScalars))
        guard let path = try? parser.parseKey(), (try? parser.expect("=")) != nil else { return nil }
        return path
    }

    static func assignment(in text: String) -> TOMLAssignmentSource? {
        var parser = Parser(source: Array(text.unicodeScalars))
        return try? parser.parseAssignmentSource()
    }

    static func inlineEntries(in value: String) -> [String]? {
        var parser = Parser(source: Array(value.unicodeScalars))
        guard (try? parser.parseInlineTable()) != nil else { return nil }
        return parser.inlineEntries.map { parser.text($0) }
    }

    private struct Parser {
        let source: [Unicode.Scalar]
        var index = 0
        var line = 1
        var root: [String: TOMLValue] = [:]
        var currentPath: [String] = []
        var outline = TOMLOutline()
        var inlineEntries: [Range<Int>] = []

        init(source: [Unicode.Scalar]) {
            self.source = source
        }

        mutating func parse() throws -> TOMLValue {
            while true {
                skipWhitespaceAndComments()
                guard index < source.count else { break }

                if peek() == "[" {
                    try parseTableHeader()
                } else {
                    let startLine = line
                    let (path, value) = try parseKeyValue()
                    outline.note(.key(table: currentPath, path: path), at: currentPath + path, line: startLine)
                    insert(value, at: currentPath + path)
                }
            }
            return .table(root)
        }

        func peek(_ offset: Int = 0) -> Unicode.Scalar? {
            let target = index + offset
            return target < source.count ? source[target] : nil
        }

        mutating func advance() -> Unicode.Scalar? {
            guard index < source.count else { return nil }
            let scalar = source[index]
            index += 1
            if scalar == "\n" { line += 1 }
            return scalar
        }

        mutating func expect(_ scalar: Unicode.Scalar) throws {
            guard peek() == scalar else {
                throw TOMLError(message: "expected \(scalar)", line: line)
            }
            _ = advance()
        }

        mutating func skipInlineWhitespace() {
            while let scalar = peek(), scalar == " " || scalar == "\t" { _ = advance() }
        }

        mutating func skipWhitespaceAndComments() {
            while let scalar = peek() {
                if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" {
                    _ = advance()
                } else if scalar == "#" {
                    while let next = peek(), next != "\n" { _ = advance() }
                } else {
                    break
                }
            }
        }

        mutating func skipToEndOfLine() throws {
            skipInlineWhitespace()
            if peek() == "#" {
                while let next = peek(), next != "\n" { _ = advance() }
            }
            if let scalar = peek(), scalar != "\n", scalar != "\r" {
                throw TOMLError(message: "unexpected trailing content \(scalar)", line: line)
            }
        }

        mutating func parseKey() throws -> [String] {
            var path: [String] = []
            repeat {
                skipInlineWhitespace()
                path.append(try parseKeyComponent())
                skipInlineWhitespace()
                if peek() == "." { _ = advance() } else { break }
            } while true
            return path
        }

        mutating func parseHeader() throws -> (path: [String], isArray: Bool) {
            try expect("[")
            let isArray = peek() == "["
            if isArray { _ = advance() }
            let path = try parseKey()
            try expect("]")
            if isArray { try expect("]") }
            try skipToEndOfLine()
            return (path, isArray)
        }

        mutating func parseTableHeader() throws {
            let (path, isArrayOfTables) = try parseHeader()
            currentPath = path

            if isArrayOfTables {
                appendTable(at: path)
                outline.note(.arrayElement(path), at: currentPath, line: line)
            } else {
                outline.note(.table(path), at: path, line: line)
                if valueAt(path) == nil {
                    insert(.table([:]), at: path)
                }
            }
        }

        mutating func parseKeyValue() throws -> ([String], TOMLValue) {
            let path = try parseKey()
            try expect("=")
            skipInlineWhitespace()
            let value = try parseValue()
            try skipToEndOfLine()
            return (path, value)
        }

        mutating func parseAssignmentSource() throws -> TOMLAssignmentSource {
            _ = try parseKey()
            try expect("=")
            skipInlineWhitespace()
            let start = index
            _ = try parseValue()
            let end = endBeforeWhitespace
            try skipToEndOfLine()
            return TOMLAssignmentSource(head: text(0..<start), value: text(start..<end), tail: text(end..<index))
        }

        var endBeforeWhitespace: Int {
            var end = index
            while end > 0, source[end - 1] == " " || source[end - 1] == "\t" { end -= 1 }
            return end
        }

        func text(_ range: Range<Int>) -> String {
            var scalars = String.UnicodeScalarView()
            scalars.append(contentsOf: source[range])
            return String(scalars)
        }

        mutating func parseKeyComponent() throws -> String {
            guard let scalar = peek() else {
                throw TOMLError(message: "unexpected end of file in key", line: line)
            }
            if scalar == "\"" || scalar == "'" {
                return try parseString()
            }
            var name = ""
            while let next = peek(), isBareKeyScalar(next) {
                name.unicodeScalars.append(next)
                _ = advance()
            }
            guard !name.isEmpty else {
                throw TOMLError(message: "empty key", line: line)
            }
            return name
        }

        func isBareKeyScalar(_ scalar: Unicode.Scalar) -> Bool {
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-"
        }

        mutating func parseValue() throws -> TOMLValue {
            guard let scalar = peek() else {
                throw TOMLError(message: "expected a value", line: line)
            }
            switch scalar {
            case "\"", "'": return .string(try parseString())
            case "[": return try parseArray()
            case "{": return try parseInlineTable()
            default: return try parseScalar()
            }
        }

        mutating func parseString() throws -> String {
            guard let quote = peek() else {
                throw TOMLError(message: "expected a string", line: line)
            }
            let isMultiline = peek(1) == quote && peek(2) == quote

            if isMultiline {
                _ = advance(); _ = advance(); _ = advance()
                if peek() == "\r" { _ = advance() }
                if peek() == "\n" { _ = advance() }

                var result = ""
                while true {
                    guard let scalar = peek() else {
                        throw TOMLError(message: "unterminated multiline string", line: line)
                    }
                    if scalar == quote, peek(1) == quote, peek(2) == quote {
                        _ = advance(); _ = advance(); _ = advance()
                        for _ in 0..<2 where peek() == quote {
                            result.unicodeScalars.append(quote)
                            _ = advance()
                        }
                        return result
                    }
                    if quote == "\"", scalar == "\\" {
                        _ = advance()
                        if endsLineAfterWhitespace() {
                            while let next = peek(), next == "\n" || next == "\r" || next == " " || next == "\t" {
                                _ = advance()
                            }
                            continue
                        }
                        result.unicodeScalars.append(try parseEscape())
                        continue
                    }
                    result.unicodeScalars.append(scalar)
                    _ = advance()
                }
            }

            _ = advance()
            var result = ""
            while true {
                guard let scalar = peek() else {
                    throw TOMLError(message: "unterminated string", line: line)
                }
                if scalar == quote {
                    _ = advance()
                    return result
                }
                if scalar == "\n" {
                    throw TOMLError(message: "newline in single-line string", line: line)
                }
                if quote == "\"", scalar == "\\" {
                    _ = advance()
                    result.unicodeScalars.append(try parseEscape())
                    continue
                }
                result.unicodeScalars.append(scalar)
                _ = advance()
            }
        }

        func endsLineAfterWhitespace() -> Bool {
            var offset = 0
            while peek(offset) == " " || peek(offset) == "\t" { offset += 1 }
            return peek(offset) == "\n" || peek(offset) == "\r"
        }

        mutating func parseEscape() throws -> Unicode.Scalar {
            guard let scalar = advance() else {
                throw TOMLError(message: "unterminated escape", line: line)
            }
            switch scalar {
            case "n": return "\n"
            case "t": return "\t"
            case "r": return "\r"
            case "\"": return "\""
            case "\\": return "\\"
            case "b": return Unicode.Scalar(8)
            case "f": return Unicode.Scalar(12)
            case "0": return Unicode.Scalar(0)
            case "u", "U":
                let width = scalar == "u" ? 4 : 8
                var hex = ""
                for _ in 0..<width {
                    guard let next = advance() else {
                        throw TOMLError(message: "truncated unicode escape", line: line)
                    }
                    hex.unicodeScalars.append(next)
                }
                guard let code = UInt32(hex, radix: 16), let value = Unicode.Scalar(code) else {
                    throw TOMLError(message: "invalid unicode escape \\\(hex)", line: line)
                }
                return value
            default:
                throw TOMLError(message: "unknown escape \\\(scalar)", line: line)
            }
        }

        mutating func parseArray() throws -> TOMLValue {
            try expect("[")
            var values: [TOMLValue] = []
            while true {
                skipWhitespaceAndComments()
                if peek() == "]" { _ = advance(); break }
                values.append(try parseValue())
                skipWhitespaceAndComments()
                if peek() == "," {
                    _ = advance()
                } else if peek() == "]" {
                    _ = advance(); break
                } else {
                    throw TOMLError(message: "expected , or ] in array", line: line)
                }
            }
            return .array(values)
        }

        mutating func parseInlineTable() throws -> TOMLValue {
            try expect("{")
            var table: [String: TOMLValue] = [:]
            var entries: [Range<Int>] = []
            while true {
                skipInlineWhitespace()
                if peek() == "}" { _ = advance(); break }
                let start = index
                let path = try parseKey()
                try expect("=")
                skipInlineWhitespace()
                let value = try parseValue()
                entries.append(start..<endBeforeWhitespace)
                Parser.insert(value, at: path, into: &table)
                skipInlineWhitespace()
                if peek() == "," {
                    _ = advance()
                } else if peek() == "}" {
                    _ = advance(); break
                } else {
                    throw TOMLError(message: "expected , or } in inline table", line: line)
                }
            }
            inlineEntries = entries
            return .table(table)
        }

        mutating func parseScalar() throws -> TOMLValue {
            var token = ""
            while let scalar = peek(), scalar != "\n", scalar != "\r", scalar != ",",
                  scalar != "]", scalar != "}", scalar != "#" {
                token.unicodeScalars.append(scalar)
                _ = advance()
            }
            let trimmed = token.trimmingCharacters(in: .whitespaces)
            switch trimmed {
            case "true": return .boolean(true)
            case "false": return .boolean(false)
            default: break
            }
            let cleaned = trimmed.replacingOccurrences(of: "_", with: "")
            if let value = Int(cleaned) { return .integer(value) }
            if let value = Double(cleaned) { return .double(value) }
            guard !trimmed.isEmpty else {
                throw TOMLError(message: "expected a value", line: line)
            }
            return .string(trimmed)
        }

        func valueAt(_ path: [String]) -> TOMLValue? {
            var current: TOMLValue = .table(root)
            for component in path {
                guard let table = current.tableValue, let next = table[component] else { return nil }
                current = next
            }
            return current
        }

        mutating func insert(_ value: TOMLValue, at path: [String]) {
            Parser.insert(value, at: path, into: &root)
        }

        mutating func appendTable(at path: [String]) {
            var existing = valueAt(path)?.arrayValue ?? []
            existing.append(.table([:]))
            Parser.insert(.array(existing), at: path, into: &root)
            currentPath = path + ["\(existing.count - 1)"]
        }

        static func insert(_ value: TOMLValue, at path: [String], into table: inout [String: TOMLValue]) {
            guard let head = path.first else { return }
            if path.count == 1 {
                if case .table(let incoming) = value,
                   case .table(let present)? = table[head], !incoming.isEmpty || present.isEmpty {
                    var merged = present
                    for (key, sub) in incoming { merged[key] = sub }
                    table[head] = .table(merged)
                } else if case .table = value, case .table? = table[head] {
                } else {
                    table[head] = value
                }
                return
            }

            if let index = Int(path[1]), index >= 0, case .array(var elements)? = table[head],
               index < elements.count {
                var element = elements[index].tableValue ?? [:]
                insert(value, at: Array(path.dropFirst(2)), into: &element)
                elements[index] = .table(element)
                table[head] = .array(elements)
                return
            }

            var child = table[head]?.tableValue ?? [:]
            insert(value, at: Array(path.dropFirst()), into: &child)
            table[head] = .table(child)
        }
    }
}
