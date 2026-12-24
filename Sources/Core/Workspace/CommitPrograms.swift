import Foundation

struct CommitTree: Sendable {
    struct Entry: Sendable {
        let mode: String
        let object: String
    }

    private static let mostLinks = 40
    private var entries: [String: Entry] = [:]
    private var repeated: Set<String> = []
    private var folders: Set<String> = []
    private(set) var attributes: [Entry] = []
    private var links: [String: Entry] = [:]

    init(listing: Data) {
        for record in Git.nulRecords(listing) {
            let halves = record.split(separator: UInt8(ascii: "\t"), maxSplits: 1)
            guard halves.count == 2 else { continue }
            let fields = String(decoding: halves[0], as: UTF8.self).split(separator: " ")
            guard fields.count == 3 else { continue }
            let entry = Entry(mode: String(fields[0]), object: String(fields[2]))
            let key = FolderNameWalk.folded(String(decoding: halves[1], as: UTF8.self))
            if entries.updateValue(entry, forKey: key) != nil { repeated.insert(key) }
            if entry.mode == "120000" { links[key] = entry }
            if key.hasSuffix(".gitattributes") { attributes.append(entry) }
            var folder = FolderNameWalk.folder(of: key)
            while !folder.isEmpty, folders.insert(folder).inserted { folder = FolderNameWalk.folder(of: folder) }
        }
    }

    enum Place {
        case nothing
        case file(Entry)
        case elsewhere
    }

    func mayHold(_ path: String) -> Bool {
        let key = FolderNameWalk.folded(path)
        if entries[key] != nil || folders.contains(key) { return true }
        guard !links.isEmpty else { return false }
        var folder = FolderNameWalk.folder(of: key)
        while !folder.isEmpty {
            if links[folder] != nil { return true }
            folder = FolderNameWalk.folder(of: folder)
        }
        return false
    }

    func place(of path: String, reading: (Entry) async throws -> Data) async throws -> Place {
        var waiting = path.split(separator: "/").map(String.init)
        var reached: [String] = []
        var followed = 0
        while !waiting.isEmpty {
            let part = waiting.removeFirst()
            if part == "." { continue }
            if part == ".." {
                guard reached.popLast() != nil else { return .elsewhere }
                continue
            }
            reached.append(part)
            let key = FolderNameWalk.folded(reached.joined(separator: "/"))
            guard !repeated.contains(key), entries[key] == nil || !folders.contains(key) else { return .elsewhere }
            guard let link = links[key] else { continue }
            followed += 1
            let target = String(decoding: try await reading(link), as: UTF8.self)
            guard followed <= Self.mostLinks, !target.hasPrefix("/") else { return .elsewhere }
            reached.removeLast()
            waiting = target.split(separator: "/").map(String.init) + waiting
        }
        guard let entry = entries[FolderNameWalk.folded(reached.joined(separator: "/"))], entry.mode.hasPrefix("100") else {
            return .nothing
        }
        return .file(entry)
    }
}

extension Git {
    static func programs(
        namedBy texts: [FolderNamingText], at commit: String, in repo: String
    ) async throws -> (programs: [FolderProgram], unreadable: [String]) {
        guard !texts.isEmpty else { return ([], []) }
        let tree = CommitTree(listing: try await checkRaw(["ls-tree", "-r", "-z", "--full-tree", commit], in: repo).stdout)
        let blob = { (entry: CommitTree.Entry) in try await checkRaw(["cat-file", "blob", entry.object], in: repo).stdout }
        var programs: [FolderProgram] = []
        var unreadable: [String] = []
        var walk = FolderNameWalk(texts, in: repo, mayExist: tree.mayHold)
        while let name = walk.next() {
            let entry: CommitTree.Entry
            switch try await tree.place(of: name.path, reading: blob) {
            case .nothing: continue
            case .elsewhere:
                unreadable.append("\(name.path) cannot be told apart from another file or leaves the folder")
                continue
            case .file(let found): entry = found
            }
            let contents = try await blob(entry)
            guard FolderNamedFiles.isProgram(name, isExecutable: entry.mode == "100755")
                || FolderNamedFiles.saysItRuns(contents) else { continue }
            let program = FolderProgram.file(.file, name.path, contents)
            walk.follow(program, at: name.path)
            if !programs.contains(where: { $0.name == name.path }) { programs.append(program) }
            guard programs.count <= FolderNameWalk.mostFiles else {
                unreadable.append(FolderNameWalk.tooMany)
                break
            }
        }
        if walk.isTooMuch { unreadable.append(FolderNameWalk.tooMany) }
        for entry in tree.attributes where !programs.isEmpty {
            guard String(decoding: try await blob(entry), as: UTF8.self).contains("working-tree-encoding") else { continue }
            unreadable.append("its files are written in another encoding than they are kept in")
            break
        }
        return (programs.sorted { $0.name < $1.name }, unreadable)
    }
}
