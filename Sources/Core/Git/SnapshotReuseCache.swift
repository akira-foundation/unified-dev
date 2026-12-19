import Foundation

struct SnapshotReuseCache {
    let gitDirectory: String
    let sessionID: SessionID
    let snapshotID: GitSnapshotID

    var workIndex: String { path(for: snapshotID, "work") }
    var index: String { path(for: snapshotID, "index") }
    var hasWorkIndex: Bool { FileManager.default.fileExists(atPath: workIndex) }

    private var name: String { "unifieddev-reuse-\(sessionID)-" }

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
        let own = name + "\(snapshotID)-"
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: gitDirectory)) ?? []
        for entry in entries where entry.hasPrefix(name) && !entry.hasPrefix(own) {
            try? FileManager.default.removeItem(atPath: (gitDirectory as NSString).appendingPathComponent(entry))
        }
    }
}
