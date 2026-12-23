import Foundation

struct RepositoryHooks: Sendable, Equatable {
    struct Hook: Sendable, Equatable {
        let name: String
        let path: String
        let contents: Data
    }

    static let names = [
        "applypatch-msg", "pre-applypatch", "post-applypatch", "pre-commit", "pre-merge-commit",
        "prepare-commit-msg", "commit-msg", "post-commit", "pre-rebase", "post-checkout", "post-merge",
        "pre-push", "pre-receive", "update", "proc-receive", "post-receive", "post-update",
        "reference-transaction", "push-to-checkout", "pre-auto-gc", "post-rewrite", "sendemail-validate",
        "fsmonitor-watchman", "p4-changelist", "p4-prepare-changelist", "p4-post-changelist",
        "p4-pre-submit", "post-index-change",
    ]

    static let mostBytes = 10_000_000

    private(set) var hooks: [Hook] = []
    private(set) var unreadable: [String] = []

    init(gitHooks directory: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) else { return }
        guard isDirectory.boolValue, let listed = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            unreadable = ["its hooks folder, \(directory), cannot be listed"]
            read(Self.names, in: directory)
            return
        }
        read(Set(listed.filter { !$0.hasSuffix(".sample") }).union(Self.names).sorted(), in: directory)
    }

    init(configured directory: String) {
        read(Self.names, in: directory)
    }

    private mutating func read(_ names: [String], in directory: String) {
        for name in names {
            let path = (directory as NSString).appendingPathComponent(name)
            guard Self.isExecutable(path) else { continue }
            let contents = Self.contents(of: path)
            if contents == nil { unreadable.append("its git hook \(name) cannot be read") }
            hooks.append(Hook(name: name, path: path, contents: contents ?? Data()))
        }
    }

    private static func contents(of path: String) -> Data? {
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= mostBytes
        else { return nil }
        return try? Data(contentsOf: file, options: .mappedIfSafe)
    }

    private static func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }
}
