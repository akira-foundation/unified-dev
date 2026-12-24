import Foundation

enum SpendColumns {
    static let createTables = """
        CREATE TABLE IF NOT EXISTS usage_files (
            path TEXT PRIMARY KEY,
            provider TEXT NOT NULL,
            size INTEGER NOT NULL,
            modified_at REAL NOT NULL,
            read_offset INTEGER NOT NULL DEFAULT 0,
            carried_model TEXT NOT NULL DEFAULT '',
            carried_directory TEXT NOT NULL DEFAULT '',
            carried_discarding INTEGER NOT NULL DEFAULT 0,
            read_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS usage_turns (
            provider TEXT NOT NULL,
            turn_key TEXT NOT NULL,
            file TEXT NOT NULL,
            day REAL NOT NULL,
            model TEXT NOT NULL,
            directory TEXT NOT NULL,
            price_tier INTEGER NOT NULL DEFAULT 0,
            fresh_input INTEGER NOT NULL DEFAULT 0,
            cache_read INTEGER NOT NULL DEFAULT 0,
            cache_write_short INTEGER NOT NULL DEFAULT 0,
            cache_write_long INTEGER NOT NULL DEFAULT 0,
            output INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (provider, turn_key)
        );
        CREATE INDEX IF NOT EXISTS usage_turns_day ON usage_turns(day);
        CREATE INDEX IF NOT EXISTS usage_turns_file ON usage_turns(file);
        """

    static let add = """
        INSERT OR IGNORE INTO usage_turns (
            provider, turn_key, file, day, model, directory, price_tier,
            fresh_input, cache_read, cache_write_short, cache_write_long, output
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """

    static let forget = "DELETE FROM usage_turns WHERE file = ?"

    static let forgetPathScopedUnder =
        "DELETE FROM usage_turns WHERE file > ?1 AND file < ?2 AND substr(turn_key, 1, length(file) + 1) = file || '#'"

    static let forgetCursorsUnder = "DELETE FROM usage_files WHERE path > ? AND path < ?"

    static let prune = "DELETE FROM usage_turns WHERE day < ?"

    static let models = "SELECT DISTINCT provider, model FROM usage_turns"

    static let takeCacheWritesOutOfInput = """
        UPDATE usage_turns
        SET cache_write_short = MIN(cache_write_short, fresh_input),
            fresh_input = fresh_input - MIN(cache_write_short, fresh_input)
        WHERE provider = ? AND cache_write_short > 0
        """

    static let reprice = """
        UPDATE usage_turns
        SET price_tier = CASE
            WHEN fresh_input + cache_read + cache_write_short + cache_write_long > ?1 THEN ?2
            ELSE ?3
        END
        WHERE provider = ?4 AND model = ?5 AND price_tier <> CASE
            WHEN fresh_input + cache_read + cache_write_short + cache_write_long > ?1 THEN ?2
            ELSE ?3
        END
        """

    static let since = """
        SELECT file, day, model, directory, provider, price_tier,
            SUM(fresh_input) AS fresh_input,
            SUM(cache_read) AS cache_read,
            SUM(cache_write_short) AS cache_write_short,
            SUM(cache_write_long) AS cache_write_long,
            SUM(output) AS output,
            COUNT(*) AS turns
        FROM usage_turns
        WHERE day >= ?
        GROUP BY file, day, model, directory, provider, price_tier
        ORDER BY day
        """

    static let rememberFile = """
        INSERT INTO usage_files (
            path, provider, size, modified_at, read_offset,
            carried_model, carried_directory, carried_discarding, read_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT (path) DO UPDATE SET
            size = excluded.size,
            modified_at = excluded.modified_at,
            read_offset = excluded.read_offset,
            carried_model = excluded.carried_model,
            carried_directory = excluded.carried_directory,
            carried_discarding = excluded.carried_discarding,
            read_at = excluded.read_at
        """

    static func values(_ turn: SpendTurn) -> [SQLValue] {
        [
            .text(turn.provider.rawValue),
            .text(turn.key),
            .text(turn.file),
            .double(turn.day.timeIntervalSince1970),
            .text(turn.model),
            .text(turn.directory),
            .int(Int64(turn.tier.rawValue)),
            .int(Int64(turn.usage.freshInput)),
            .int(Int64(turn.usage.cacheRead)),
            .int(Int64(turn.usage.cacheWriteShort)),
            .int(Int64(turn.usage.cacheWriteLong)),
            .int(Int64(turn.usage.output)),
        ]
    }

    static func repricing(_ model: String, provider: AgentKind) -> [SQLValue] {
        let pricing = ModelPrices.pricing(for: model, provider: provider)
        let above = pricing?.tier(forPrompt: .max) ?? .unpriced
        let base = pricing?.tier(forPrompt: 0) ?? .unpriced
        return [
            .int(Int64(pricing?.aboveTokens ?? .max)),
            .int(Int64(above.rawValue)),
            .int(Int64(base.rawValue)),
            .text(provider.rawValue),
            .text(model),
        ]
    }

    static func values(_ cursor: TranscriptCursor, at date: Date) -> [SQLValue] {
        [
            .text(cursor.path),
            .text(cursor.provider.rawValue),
            .int(Int64(cursor.size)),
            .double(cursor.modifiedAt.timeIntervalSince1970),
            .int(Int64(cursor.offset)),
            .text(cursor.carry.model),
            .text(cursor.carry.directory),
            .int(cursor.carry.isDiscarding ? 1 : 0),
            .double(date.timeIntervalSince1970),
        ]
    }

    static func day(from row: Row) -> SpendDay {
        SpendDay(
            provider: AgentKind(rawValue: row.string("provider") ?? "") ?? .claudeCode,
            day: row.date("day") ?? Date(timeIntervalSince1970: 0),
            model: row.string("model") ?? "",
            directory: row.string("directory") ?? "",
            file: row.string("file") ?? "",
            usage: TokenUsage(
                freshInput: Int(row.int("fresh_input") ?? 0),
                cacheRead: Int(row.int("cache_read") ?? 0),
                cacheWriteShort: Int(row.int("cache_write_short") ?? 0),
                cacheWriteLong: Int(row.int("cache_write_long") ?? 0),
                output: Int(row.int("output") ?? 0)
            ),
            turns: Int(row.int("turns") ?? 0),
            tier: PriceTier(rawValue: Int(row.int("price_tier") ?? 0)) ?? .base
        )
    }

    static func cursor(from row: Row) -> TranscriptCursor {
        TranscriptCursor(
            path: row.string("path") ?? "",
            provider: AgentKind(rawValue: row.string("provider") ?? "") ?? .claudeCode,
            size: Int(row.int("size") ?? 0),
            modifiedAt: row.date("modified_at") ?? Date(timeIntervalSince1970: 0),
            offset: Int(row.int("read_offset") ?? 0),
            carry: TranscriptCarry(
                model: row.string("carried_model") ?? "",
                directory: row.string("carried_directory") ?? "",
                isDiscarding: row.bool("carried_discarding")
            )
        )
    }
}
