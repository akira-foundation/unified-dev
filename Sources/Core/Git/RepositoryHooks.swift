import Foundation

struct RepositoryHooks: Sendable, Equatable {
    struct Hook: Sendable, Equatable {
        let name: String
        let path: String
        let contents: Data
        var label: String?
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
    private(set) var beside: [Hook] = []

    init(gitHooks directory: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) else { return }
        guard isDirectory.boolValue, let listed = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            unreadable = ["its hooks folder, \(directory), cannot be listed"]
            read(Self.names, in: directory)
            return
        }
        defer { if !hooks.isEmpty { readFiles(in: directory, labelled: ".git/hooks") } }
        read(Set(listed.filter { !$0.hasSuffix(".sample") }).union(Self.names).sorted(), in: directory)
    }

    init(configured directory: String, of root: String) {
        read(Self.names, in: directory)
        guard !hooks.isEmpty, let realRoot = Git.realPath(root), let real = Git.realPath(directory),
              real.hasPrefix(realRoot + "/") else { return }
        let folder = root + real.dropFirst(realRoot.count)
        readFiles(in: folder)
        let above = (folder as NSString).deletingLastPathComponent
        if above != root { readFiles(in: above) }
    }

    private mutating func readFiles(in folder: String, labelled label: String? = nil) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
            unreadable.append("its hooks folder, \(folder), cannot be listed")
            return
        }
        let known = Set(hooks.compactMap { Git.realPath($0.path) })
        for name in names.sorted() where !name.hasSuffix(".sample") && name != ".DS_Store" {
            let path = "\(folder)/\(name)"
            var isDirectory: ObjCBool = false
            guard let real = Git.realPath(path), !known.contains(real),
                  FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            guard case .contents(let contents) = FileReading.of(path, atMost: Self.mostBytes) else {
                unreadable.append("\(name), beside its git hooks, cannot be read")
                continue
            }
            beside.append(Hook(name: name, path: path, contents: contents, label: label.map { "\($0)/\(name)" }))
        }
    }

    private mutating func read(_ names: [String], in directory: String) {
        for name in names {
            let path = (directory as NSString).appendingPathComponent(name)
            guard Self.isExecutable(path) else { continue }
            var contents = Data()
            if case .contents(let read) = FileReading.of(path, atMost: Self.mostBytes) {
                contents = read
            } else {
                unreadable.append("its git hook \(name) cannot be read")
            }
            hooks.append(Hook(name: name, path: path, contents: contents))
        }
    }

    private static func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }
}
