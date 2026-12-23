import Foundation

enum TOMLScan {
    struct Header {
        var index: Int
        var path: [String]
        var isArray: Bool
    }

    struct Assignment {
        var lines: Range<Int>
        var path: [String]
        var source: TOMLAssignmentSource
    }

    struct Outline {
        var headers: [Header] = []
        var assignments: [Assignment] = []
    }

    static func outline(_ lines: [String]) -> Outline {
        var outline = Outline()
        var index = 0
        while index < lines.count {
            if let header = TOML.header(in: lines[index]) {
                outline.headers.append(Header(index: index, path: header.path, isArray: header.isArray))
                index += 1
                continue
            }
            guard let found = assignment(in: lines, at: index) else {
                index += 1
                continue
            }
            outline.assignments.append(found)
            index = found.lines.upperBound
        }
        return outline
    }

    private static func assignment(in lines: [String], at index: Int) -> Assignment? {
        guard let path = TOML.assignedKey(in: lines[index]) else { return nil }
        let source = TOML.assignment(in: lines[index])
            ?? TOML.assignment(in: lines[index...].joined(separator: "\n"))
        guard let source else { return nil }
        let length = source.value.unicodeScalars.count { $0 == "\n" } + 1
        return Assignment(lines: index..<(index + length), path: path, source: source)
    }
}
