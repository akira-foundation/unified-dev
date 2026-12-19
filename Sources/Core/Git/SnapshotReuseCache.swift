import Foundation

struct SnapshotReuseCache {
    let gitDirectory: String
    let sessionID: SessionID
    let snapshotID: GitSnapshotID

    var workIndex: String { path(for: snapshotID, "work") }
    var index: String { path(for: snapshotID, "index") }
    var hasWorkIndex: Bool { FileManager.default.fileExists(atPath: workIndex) }

    static let prefix = "unifieddev-reuse-"
    static let abandonedAfter: TimeInterval = 7 * 24 * 60 * 60

    private var name: String { Self.prefix + "\(sessionID)-" }

    private func path(for id: GitSnapshotID, _ kind: String) -> String {
        (gitDirectory as NSString).appendingPathComponent(name + "\(id)-\(kind)")
    }

    func recordIndex(copying source: String) throws {
        try? FileManager.default.removeItem(atPath: index)
        try FileManager.default.copyItem(atPath: source, toPath: index)
    }

    func keep(workIndex source: String) {
        try? FileManager.default.removeItem(atPath: workIndex)
        guard (try? FileManager.default.moveItem(atPath: source, toPath: workIndex)) != nil else { return discard() }
        removeOthers()
    }

    func discard() {
        for file in [workIndex, index] { try? FileManager.default.removeItem(atPath: file) }
    }

    func move(to id: GitSnapshotID) {
        let next = SnapshotReuseCache(gitDirectory: gitDirectory, sessionID: sessionID, snapshotID: id)
        for (from, to) in [(workIndex, next.workIndex), (index, next.index)]
        where FileManager.default.fileExists(atPath: from) {
            try? FileManager.default.moveItem(atPath: from, toPath: to)
        }
        next.removeOthers()
    }

    func matchesIndex(at indexPath: String, wasPresent: Bool) -> Bool {
        guard wasPresent else { return !FileManager.default.fileExists(atPath: indexPath) }
        guard let current = try? Data(contentsOf: URL(fileURLWithPath: indexPath)),
              let recorded = try? Data(contentsOf: URL(fileURLWithPath: index)) else { return false }
        return current == recorded
    }

    private func removeOthers() {
        let now = Date()
        if FileManager.default.fileExists(atPath: index) {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: index)
        }
        let own = name + "\(snapshotID)-"
        let entries = ((try? FileManager.default.contentsOfDirectory(atPath: gitDirectory)) ?? [])
            .filter { $0.hasPrefix(Self.prefix) && !$0.hasPrefix(own) }
        let lastUsed = Dictionary(grouping: entries, by: Self.pairName).mapValues { pair in
            pair.compactMap { modified(at: $0) }.max() ?? now
        }
        let abandoned = now.addingTimeInterval(-Self.abandonedAfter)
        for entry in entries where entry.hasPrefix(name) || lastUsed[Self.pairName(entry), default: now] < abandoned {
            try? FileManager.default.removeItem(atPath: (gitDirectory as NSString).appendingPathComponent(entry))
        }
    }

    private func modified(at entry: String) -> Date? {
        let path = (gitDirectory as NSString).appendingPathComponent(entry)
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private static func pairName(_ entry: String) -> String {
        guard let dash = entry.lastIndex(of: "-") else { return entry }
        return String(entry[..<dash])
    }
}
