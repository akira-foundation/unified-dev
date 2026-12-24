import Foundation

struct InnerRepositories: Sendable, Equatable {
    struct Limits: Sendable {
        var entries = 400_000
        var repositories = 200
        var time = Duration.seconds(15)
    }

    static let tooLong = "it holds too much to search for other repositories in the time Unified Dev gives it"

    private(set) var places: [String] = []
    private(set) var unreadable: [String] = []

    static func search(_ root: String, within limits: Limits = Limits()) async -> InnerRepositories {
        await Task.detached(priority: .userInitiated) { InnerRepositories(under: root, within: limits) }.value
    }

    init(under root: String, within limits: Limits) {
        let deadline = ContinuousClock.now + limits.time
        var waiting = [""]
        var seen = 0
        while let folder = waiting.popLast() {
            guard let entries = Self.entries(of: Self.path(folder, under: root)) else {
                unreadable.append("\(folder.isEmpty ? root : folder) cannot be listed")
                continue
            }
            seen += entries.count
            if Self.holdsARepository(entries, at: folder) { places.append(folder) }
            guard seen <= limits.entries, places.count <= limits.repositories, ContinuousClock.now < deadline else {
                unreadable.append(Self.tooLong)
                break
            }
            waiting += entries.filter(\.isFolder).map { folder.isEmpty ? $0.name : "\(folder)/\($0.name)" }
        }
        places.sort { (Self.isInsideGit($0) ? 1 : 0, $0) < (Self.isInsideGit($1) ? 1 : 0, $1) }
    }

    static func path(_ folder: String, under root: String) -> String {
        folder.isEmpty ? root : "\(root)/\(folder)"
    }

    private struct Entry {
        let name: String
        let isFolder: Bool
    }

    private static func holdsARepository(_ entries: [Entry], at folder: String) -> Bool {
        guard !folder.isEmpty else { return false }
        let names = Set(entries.map { $0.name.lowercased() })
        if names.contains(".git") { return true }
        let parts = folder.lowercased().split(separator: "/")
        guard names.contains("head"), parts.last != ".git", !parts.suffix(3).starts(with: [".git", "worktrees"]) else {
            return false
        }
        return names.contains("commondir") || names.isSuperset(of: ["objects", "refs"])
    }

    private static func isInsideGit(_ folder: String) -> Bool {
        folder.lowercased().split(separator: "/").contains(".git")
    }

    private static func entries(of folder: String) -> [Entry]? {
        guard let stream = opendir(folder) else { return nil }
        defer { closedir(stream) }
        var found: [Entry] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else { return errno == 0 ? found : nil }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            guard name != ".", name != ".." else { continue }
            found.append(Entry(name: name, isFolder: isFolder(entry.pointee.d_type, at: "\(folder)/\(name)")))
        }
    }

    private static func isFolder(_ type: UInt8, at path: String) -> Bool {
        guard type == DT_UNKNOWN else { return type == DT_DIR }
        var status = stat()
        return lstat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
    }
}
