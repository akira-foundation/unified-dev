import Foundation

enum SettingsEditCheck {
    static func refusal(reading lines: SettingsLines) -> SettingsWriteRefusal? {
        guard !lines.hasStrayCarriageReturn else { return .strayCarriageReturn }
        do {
            _ = try TOML.parse(lines.content)
            return nil
        } catch {
            return .invalid(error)
        }
    }

    static func refusal(
        before: SettingsLines, after: SettingsLines, path: [String], writing rendered: String?
    ) -> SettingsWriteRefusal? {
        guard let original = try? TOML.parseOutlined(before.content),
              let edited = try? TOML.parseOutlined(after.content)
        else { return .unsafe(path) }

        let introduced = edited.outline.conflicts.subtracting(original.outline.conflicts)
        if let twice = introduced.min(by: { $0.lexicographicallyPrecedes($1) }) { return .definedTwice(twice) }

        guard isSame(pruned(edited.value, of: path), pruned(original.value, of: path)) else { return .unsafe(path) }
        guard let rendered else { return nil }
        let expected = try? TOML.parse("value = \(rendered)")["value"]
        return edited.value.value(at: path) == expected ? nil : .unsafe(path)
    }

    private static func isSame(_ left: TOMLValue?, _ right: TOMLValue?) -> Bool {
        switch (left, right) {
        case (.double(let left), .double(let right)):
            return left == right || (left.isNaN && right.isNaN)
        case (.array(let left), .array(let right)):
            return left.count == right.count && zip(left, right).allSatisfy { isSame($0, $1) }
        case (.table(let left), .table(let right)):
            return left.count == right.count && left.allSatisfy { isSame($0.value, right[$0.key]) }
        default:
            return left == right
        }
    }

    private static func pruned(_ value: TOMLValue, of path: [String]) -> TOMLValue? {
        guard !path.isEmpty else { return nil }
        guard case .table(let table) = value else { return value }
        let kept = table.reduce(into: [String: TOMLValue]()) { result, entry in
            let isOnPath = entry.key == path[0]
            result[entry.key] = isOnPath ? pruned(entry.value, of: Array(path.dropFirst())) : entry.value
        }
        return kept.isEmpty ? nil : .table(kept)
    }
}
