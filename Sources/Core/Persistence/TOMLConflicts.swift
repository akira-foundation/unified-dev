import Foundation

extension TOMLOutline {
    var conflicts: Set<[String]> {
        var definitions = TOMLDefinitions()
        return Set(statements.compactMap { definitions.conflict(defining: $0) })
    }
}

private struct TOMLDefinitions {
    private var tables: Set<[String]> = []
    private var parents: Set<[String]> = []
    private var dotted: Set<[String]> = []
    private var arrays: Set<[String]> = []
    private var values: Set<[String]> = []

    mutating func conflict(defining statement: TOMLStatement) -> [String]? {
        switch statement {
        case .table(let path):
            let clashes = [tables, dotted, values, arrays].contains { $0.contains(path) }
                || Self.ancestors(of: path).contains { values.contains($0) || arrays.contains($0) }
            tables.insert(path)
            parents.formUnion(Self.ancestors(of: path))
            return clashes ? path : nil
        case .arrayElement(let path):
            let clashes = [tables, parents, dotted, values].contains { $0.contains(path) }
                || Self.ancestors(of: path).contains { values.contains($0) }
            arrays.insert(path)
            parents.formUnion(Self.ancestors(of: path))
            return clashes ? path : nil
        case .key(let table, let path):
            let full = table + path
            let owners = Self.ancestors(of: full).filter { $0.count > table.count }
            let clashes = [tables, parents, dotted, values, arrays].contains { $0.contains(full) }
                || owners.contains { values.contains($0) || tables.contains($0) || arrays.contains($0) }
            values.insert(full)
            dotted.formUnion(owners)
            return clashes ? full : nil
        }
    }

    private static func ancestors(of path: [String]) -> [[String]] {
        (1..<max(path.count, 1)).map { Array(path.prefix($0)) }
    }
}
