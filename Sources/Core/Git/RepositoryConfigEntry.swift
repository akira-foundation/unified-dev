import Foundation

struct RepositoryConfigEntry: Sendable, Equatable {
    static let recordFields = 3

    let scope: String
    let origin: String
    let name: String
    let value: String?
    let record: Data

    static func entries(in listing: Data) throws -> [RepositoryConfigEntry] {
        let fields = Git.nulRecords(listing)
        guard fields.count.isMultiple(of: recordFields) else {
            throw RepositorySetupTrouble.unknownListing
        }
        return try stride(from: 0, to: fields.count, by: recordFields).map { start in
            let entry = RepositoryConfigEntry(
                scope: String(decoding: fields[start], as: UTF8.self),
                origin: String(decoding: fields[start + 1], as: UTF8.self),
                record: Data(fields[start + 2])
            )
            guard entry.isTheOwners || String(data: entry.record, encoding: .utf8) != nil else {
                throw RepositorySetupTrouble.unknownListing
            }
            return entry
        }
    }

    init(scope: String, origin: String, record: Data) {
        self.scope = scope
        self.origin = origin
        self.record = record
        let separator = record.firstIndex(of: UInt8(ascii: "\n"))
        name = String(decoding: record[..<(separator ?? record.endIndex)], as: UTF8.self)
        value = separator.map { String(decoding: record[record.index(after: $0)...], as: UTF8.self) }
    }

    init(name: String, value: String?) {
        self.init(
            scope: "local", origin: "file:.git/config",
            record: Data((value.map { "\(name)\n\($0)" } ?? name).utf8)
        )
    }

    private var isTheOwners: Bool { ["system", "global"].contains(scope) }

    var isTheRepositorysOwn: Bool { ["local", "worktree"].contains(scope) }

    var section: String {
        String(name[..<(name.firstIndex(of: ".") ?? name.endIndex)]).lowercased()
    }

    var variable: String {
        guard let lastDot = name.lastIndex(of: ".") else { return "" }
        return name[name.index(after: lastDot)...].lowercased()
    }

    var subsection: String? {
        guard let firstDot = name.firstIndex(of: "."), let lastDot = name.lastIndex(of: "."), firstDot < lastDot else {
            return nil
        }
        return String(name[name.index(after: firstDot)..<lastDot])
    }

    var isInclude: Bool { ["include", "includeif"].contains(section) && variable == "path" }

    var namesHooks: Bool { section == "core" && subsection == nil && variable == "hookspath" }

    var pointsHooksIntoTheFolder: Bool {
        guard namesHooks, let value, !value.isEmpty else { return false }
        return !["/", "~", "%(", ":("].contains { value.hasPrefix($0) }
    }

    func file(from root: String) -> String? {
        let prefix = "file:"
        guard origin.hasPrefix(prefix) else { return nil }
        return Self.absolute(String(origin.dropFirst(prefix.count)), from: root)
    }

    func includedFile(from root: String) throws -> String? {
        guard isInclude, let value, let holder = file(from: root) else { return nil }
        return try Self.openable(value, from: (holder as NSString).deletingLastPathComponent)
    }

    static func openable(_ path: String, from directory: String) throws -> String {
        guard !["%(", ":("].contains(where: { path.utf8.starts(with: $0.utf8) }) else {
            throw RepositorySetupTrouble.pathOnlyGitKnows(path)
        }
        return absolute(path, from: directory)
    }

    static func absolute(_ path: String, from directory: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return expanded.utf8.starts(with: "/".utf8) ? expanded : "\(directory)/\(expanded)"
    }
}
