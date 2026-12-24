import Foundation

enum DroppedColumn {
    static func drop(_ column: String, from table: String, in db: SQLiteDatabase) throws {
        for index in try indexes(on: table, naming: column, in: db) {
            try db.execute("DROP INDEX \(quoted(index));")
        }
        try db.execute("ALTER TABLE \(table) DROP COLUMN \(column);")
    }

    private static func indexes(on table: String, naming column: String, in db: SQLiteDatabase) throws -> [String] {
        try db.query(
            "SELECT name, sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ?",
            [.text(table)]
        ).compactMap { row in
            guard let name = row.string("name"), let sql = row.string("sql"), names(column, in: sql) else { return nil }
            return name
        }
    }

    private static func names(_ column: String, in createIndex: String) -> Bool {
        guard let opening = createIndex.firstIndex(of: "(") else { return false }
        return createIndex[opening...].range(
            of: "\\b\(NSRegularExpression.escapedPattern(for: column))\\b",
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    private static func quoted(_ identifier: String) -> String {
        "\"\(identifier.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
