import Testing
import Foundation
@testable import Core

@Suite("A database with an index on a column the migration removes", .tags(.persistence), .scratchDirectory)
struct IndexedAccountColumnTests {
    struct IndexShape: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let sql: String
    }

    private struct OldDatabase {
        let path: String
        let connection: SQLiteDatabase
    }

    static let shapes = [
        IndexShape(testDescription: "plain", sql: "CREATE INDEX added ON repos(account_id)"),
        IndexShape(testDescription: "quoted", sql: "CREATE INDEX added ON repos(\"account_id\" DESC)"),
        IndexShape(testDescription: "other case", sql: "CREATE INDEX added ON Repos(ACCOUNT_ID)"),
        IndexShape(testDescription: "composite", sql: "CREATE UNIQUE INDEX added ON repos(path, account_id)"),
        IndexShape(testDescription: "partial", sql: "CREATE INDEX added ON repos(name) WHERE account_id IS NOT NULL"),
        IndexShape(testDescription: "expression", sql: "CREATE INDEX added ON repos(lower(account_id))"),
        IndexShape(testDescription: "awkward name", sql: "CREATE INDEX \"an \"\"odd\"\" name\" ON repos(account_id)"),
    ]

    private func oldDatabase() throws -> OldDatabase {
        let path = TestScratch.unique("old") + ".sqlite"
        let connection = try SQLiteDatabase(path: path)
        try connection.execute(try fixtureLines("account-column-schema.sql").joined(separator: "\n"))
        try connection.execute("""
            INSERT INTO agent_accounts (id, provider, directory, created_at) VALUES ('work', 'claudeCode', '/a/work', 1);
            INSERT INTO repos (id, name, path, created_at, account_id) VALUES ('project', 'p', '/p', 1, 'work');
            INSERT INTO workspaces (id, repo_id, name, branch, path, base_branch, created_at, last_activity_at, account_id)
            VALUES ('workspace', 'project', 'w', 'b', '/w', 'main', 1, 1, 'work');
            """)
        return OldDatabase(path: path, connection: connection)
    }

    private func schema(_ db: SQLiteDatabase) throws -> [String] {
        try db.query("SELECT type || ' ' || name || ' ' || COALESCE(sql, '') AS entry FROM sqlite_master ORDER BY entry")
            .compactMap { $0.string("entry") }
    }

    private func indexNames(_ db: SQLiteDatabase) throws -> Set<String> {
        Set(try db.query("SELECT name FROM sqlite_master WHERE type = 'index'").compactMap { $0.string("name") })
    }

    private func hasAccountColumn(_ table: String, in db: SQLiteDatabase) throws -> Bool {
        try db.query("PRAGMA table_info(\(table));").contains { $0.string("name") == "account_id" }
    }

    private func expectMoved(at path: String) async throws {
        let store = try Store(path: path)
        let after = try SQLiteDatabase(path: path)
        #expect(try await store.agentAccountChoices().repos == [RepoID("project"): [.claudeCode: AgentAccountID("work")]])
        #expect(try await store.workspace(id: WorkspaceID("workspace"))?.path == "/w")
        #expect(try !hasAccountColumn("repos", in: after))
        #expect(try !hasAccountColumn("workspaces", in: after))
        #expect(try after.query("PRAGMA integrity_check;").first?.string("integrity_check") == "ok")
        #expect(try after.query("PRAGMA foreign_key_check;").isEmpty)
    }

    @Test("opens and carries the choice, whatever shape the index has", arguments: shapes)
    func opensWithAnIndexOnProjects(shape: IndexShape) async throws {
        let old = try oldDatabase()
        try old.connection.execute(shape.sql)

        try await expectMoved(at: old.path)
        try await expectMoved(at: old.path)
    }

    @Test("opens when both tables carry an index, and keeps every index on another column")
    func keepsTheOtherIndexes() async throws {
        let old = try oldDatabase()
        try old.connection.execute("""
            CREATE INDEX repos_account ON repos(account_id);
            CREATE INDEX workspaces_account ON workspaces(account_id);
            CREATE UNIQUE INDEX repos_name_account ON repos(name, account_id);
            CREATE INDEX account_id ON repos(name);
            CREATE INDEX sessions_account ON sessions(account_id);
            ALTER TABLE repos ADD COLUMN old_account_id TEXT;
            CREATE INDEX repos_old_account ON repos(old_account_id);
            """)
        let before = try indexNames(old.connection)

        try await expectMoved(at: old.path)

        let kept = before.subtracting(["repos_account", "repos_name_account", "workspaces_account"])
        #expect(try indexNames(old.connection).isSuperset(of: kept))
        #expect(try indexNames(old.connection).isDisjoint(with: before.subtracting(kept)))
    }

    @Test("a removal that fails after the indexes went puts back the indexes, the columns and the rows")
    func aFailedRemovalLeavesTheDatabaseAsItWas() async throws {
        let old = try oldDatabase()
        try old.connection.execute("""
            CREATE INDEX repos_account ON repos(account_id);
            CREATE INDEX workspaces_account ON workspaces(account_id);
            ALTER TABLE repos ADD COLUMN account_copy AS (account_id);
            """)
        let before = try schema(old.connection)

        let failure = #expect(throws: SQLiteError.self) {
            try AgentAccountChoiceColumns.migrate(old.connection, defaults: [])
        }

        #expect(failure?.description.contains("error in table repos") == true)
        #expect(try schema(old.connection) == before)
        #expect(try old.connection.query("SELECT account_id FROM repos").first?.string("account_id") == "work")
        #expect(try old.connection.query("SELECT account_id FROM workspaces").first?.string("account_id") == "work")
        #expect(throws: SQLiteError.self) { _ = try Store(path: old.path) }

        try old.connection.execute("ALTER TABLE repos DROP COLUMN account_copy;")
        try await expectMoved(at: old.path)
    }

    @Test("a move the process died in the middle of is finished by the next open")
    func anInterruptedMoveIsFinishedByTheNextOpen() async throws {
        let old = try oldDatabase()
        try old.connection.execute("""
            CREATE INDEX repos_account ON repos(account_id);
            CREATE INDEX workspaces_account ON workspaces(account_id);
            WITH RECURSIVE counted(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM counted WHERE n < 200)
            INSERT INTO repos (id, name, path, created_at) SELECT 'r' || n, printf('%2000d', n), '/r' || n, 1 FROM counted;
            PRAGMA cache_size = 1;
            PRAGMA cache_spill = 1;
            PRAGMA wal_checkpoint(TRUNCATE);
            """)
        let before = try schema(old.connection)
        let crashed = TestScratch.unique("crashed") + ".sqlite"

        try old.connection.execute("BEGIN IMMEDIATE;")
        try AgentAccountChoiceColumns.move(old.connection, defaults: [])
        for suffix in ["", "-wal"] {
            try FileManager.default.copyItem(atPath: old.path + suffix, toPath: crashed + suffix)
        }
        try old.connection.execute("ROLLBACK;")

        #expect(try !Data(contentsOf: URL(filePath: crashed + "-wal")).isEmpty)
        #expect(try schema(try SQLiteDatabase(path: crashed)) == before)
        try await expectMoved(at: crashed)
    }
}
