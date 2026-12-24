import Foundation

struct FolderName: Sendable, Hashable {
    enum Use: Int, Sendable {
        case named
        case nearRunner
        case interpreted
    }

    let path: String
    let use: Use
}

struct FolderNamingText: Sendable, Equatable {
    let contents: Data
    var name = ""
    var folders: [String] = []
}

struct FolderNameWalk {
    static let mostFiles = 64
    static let tooMany = "its scripts name too many other files"
    private static let mostFolders = 32
    private static let mostNames = 200_000

    private struct Visit: Hashable {
        let name: FolderName
        let folders: Set<String>
    }

    private static let mostVisits = 5_000

    private let root: String
    private let mayExist: (String) -> Bool
    private var waiting: [FolderNamingText]
    private var names: [FolderName] = []
    private var visited: Set<Visit> = []
    private var folders: [String] = []
    private(set) var isTooMuch = false

    init(_ texts: [FolderNamingText], in root: String, mayExist: @escaping (String) -> Bool) {
        self.root = root
        self.mayExist = mayExist
        waiting = texts
    }

    mutating func next() -> FolderName? {
        while names.isEmpty, !isTooMuch, let text = waiting.popLast() {
            let found = names(in: text)
            let around = Set(folders)
            names = found.filter { visited.insert(Visit(name: $0, folders: around)).inserted }
            if visited.count > Self.mostVisits { isTooMuch = true }
        }
        return isTooMuch ? nil : names.popLast()
    }

    mutating func follow(_ program: FolderProgram, at path: String) {
        guard !program.isCompiled else { return }
        waiting.append(FolderNamingText(contents: program.contents, name: path, folders: folders))
    }

    static func folder(of path: String) -> String { (path as NSString).deletingLastPathComponent }

    static func folded(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased().uppercased().lowercased()
    }

    private mutating func names(in text: FolderNamingText) -> [FolderName] {
        let words = FolderWords(String(decoding: text.contents, as: UTF8.self), named: text.name)
        folders = Self.around(text)
        guard words.folders.count <= Self.mostNames / Self.mostFolders else { return stop() }
        for target in words.folders.sorted() + words.folders.sorted() {
            let targets = candidates(target)
            for folder in folders {
                for path in targets.compactMap({ Self.normalised("\(folder)/\($0)") }) where !folders.contains(path) && mayExist(path) {
                    folders.append(path)
                }
            }
            guard folders.count <= Self.mostFolders else { return stop() }
        }
        guard words.uses.count * folders.count <= Self.mostNames else { return stop() }
        var found: [String: FolderName.Use] = [:]
        for (word, use) in words.uses {
            for candidate in candidates(word) {
                for path in folders.compactMap({ Self.normalised("\($0)/\(candidate)") }) where mayExist(path) {
                    found[path] = max(found[path] ?? .named, use)
                }
            }
        }
        return found.map { FolderName(path: $0.key, use: $0.value) }.sorted { $0.path < $1.path }
    }

    private mutating func stop() -> [FolderName] {
        isTooMuch = true
        return []
    }

    private static func around(_ text: FolderNamingText) -> [String] {
        var folders = text.folders.isEmpty ? [""] : text.folders
        var folder = folder(of: text.name)
        while !folder.isEmpty, folder != "/" {
            if !folders.contains(folder) { folders.append(folder) }
            folder = Self.folder(of: folder)
        }
        return folders
    }

    private func candidates(_ word: String) -> [String] {
        let home = NSHomeDirectory()
        let word = word.hasPrefix("~/") ? home + word.dropFirst(1) : word
        if word.hasPrefix(root + "/") { return [String(word.dropFirst(root.count + 1))] }
        let afterVariable = word.firstIndex(of: "/").map { String(word[word.index(after: $0)...]) }
        return [word.hasPrefix("/") ? nil : word, afterVariable].compactMap(\.self).filter { !$0.isEmpty }
    }

    private static func normalised(_ path: String) -> String? {
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            guard part == ".." else { parts.append(part); continue }
            guard parts.popLast() != nil else { return nil }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }
}

extension FolderName.Use: Comparable {
    static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
}
