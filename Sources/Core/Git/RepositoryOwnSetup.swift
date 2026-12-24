import Foundation

public struct RepositoryOwnSetup: Sendable, Equatable {
    static let mostLines = 1_000

    let root: String
    let findings: [RepositorySetupFinding]
    let isTooLong: Bool
    let unreadable: [String]
    let fingerprint: String
    let programs: [FolderProgram]
    let texts: [FolderNamingText]

    init(
        root: String, place: String? = nil, active: [RepositoryConfigEntry], dormant: [RepositoryConfigEntry],
        hooks: [RepositoryHooks], unreadable: [String]
    ) {
        let plain = RepositoryPlainSettings(among: active)
        let entries = active + dormant
        let asking = entries.filter { !plain.covers($0) }
        let found = hooks.flatMap(\.hooks)
        let beside = hooks.flatMap(\.beside)
        let texts = asking.compactMap { $0.value.map { FolderNamingText(contents: Data($0.utf8)) } }
            + found.map { FolderNamingText(contents: $0.contents, name: Self.path($0.path, in: root) ?? "") }
            + beside.map { FolderNamingText(contents: $0.contents, name: Self.path($0.path, in: root) ?? "") }
        let named = FolderNamedFiles(namedBy: texts, in: root, place: place)
        let kept = beside.map { file in
            let path = file.label ?? Self.path(file.path, in: root) ?? file.path
            return FolderProgram.file(.file, place.map { "\($0)/\(path)" } ?? path, file.contents)
        }
        let programs = kept + named.programs.filter { program in !kept.contains { $0.name == program.name } }
        let prefix = place.map { "\($0): " } ?? ""
        self.init(
            root: root,
            findings: asking.map { RepositorySetupFinding(setting: $0, in: place) }
                + found.map { RepositorySetupFinding(hook: $0, in: place) }
                + programs.map(RepositorySetupFinding.init(program:)),
            unreadable: (unreadable + hooks.flatMap(\.unreadable) + named.unreadable).map { prefix + $0 },
            fingerprint: ContentDigest.of(
                entries.flatMap { [Data($0.origin.utf8), $0.record] }
                    + found.flatMap { [Data($0.path.utf8), $0.contents] }
                    + programs.map { Data($0.item.utf8) }
            ),
            programs: programs, texts: texts
        )
    }

    private static func path(_ path: String, in root: String) -> String? {
        path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : nil
    }

    init(root: String, unreadable: String) {
        self.init(root: root, active: [], dormant: [], hooks: [], unreadable: [unreadable])
    }

    init(
        root: String, findings: [RepositorySetupFinding], unreadable: [String], fingerprint: String,
        programs: [FolderProgram], texts: [FolderNamingText], isTooLong: Bool = false
    ) {
        self.root = root
        self.isTooLong = isTooLong
            || findings.reduce(0) { $0 + $1.length } > RepositorySetupQuestion.mostCharacters
            || findings.reduce(0) { $0 + $1.lines } > Self.mostLines
        self.findings = self.isTooLong ? findings.filter { $0.length == 0 } : findings
        self.unreadable = unreadable
        self.fingerprint = fingerprint
        self.programs = programs
        self.texts = texts
    }

    var items: Set<String> { Set(findings.map(\.item)) }
}

extension Git {
    private static let mostIncludedFiles = 32

    static func ownSetup(
        of root: String, place: String? = nil, git: [String] = []
    ) async -> RepositoryOwnSetup {
        do {
            let listing = try await checkRaw(
                git + ["config", "--null", "--list", "--show-scope", "--show-origin", "--includes"], in: root
            )
            let everything = try RepositoryConfigEntry.entries(in: listing.stdout)
            let gitDirectory = try await gitDirectory(of: root, git: git)
            let active = everything.filter {
                $0.isTheRepositorysOwn && !(place != nil && isOwnFolder($0, of: root, gitDirectory: gitDirectory))
            }
            let dormant = try await dormantIncludes(of: active, in: root, git: git)
            let configured = (everything.filter(\.pointsHooksIntoTheFolder) + active + dormant).filter(\.namesHooks)
                .compactMap(\.value).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return try RepositoryOwnSetup(
                root: root, place: place, active: active, dormant: dormant + RepositoryLegacyRemotes.entries(in: gitDirectory),
                hooks: [RepositoryHooks(gitHooks: (gitDirectory as NSString).appendingPathComponent("hooks"))]
                    + configured.map { RepositoryHooks(configured: try RepositoryConfigEntry.openable($0, from: root), of: root) },
                unreadable: []
            )
        } catch {
            return RepositoryOwnSetup(root: root, unreadable: (place.map { "\($0): " } ?? "") + error.readableMessage)
        }
    }

    private static func isOwnFolder(_ entry: RepositoryConfigEntry, of root: String, gitDirectory: String) -> Bool {
        guard entry.name.lowercased() == "core.worktree", let value = entry.value else { return false }
        guard let folder = realPath(RepositoryConfigEntry.absolute(value, from: gitDirectory)) else { return true }
        return folder == realPath(root)
            || repositoryPaths(in: folder).flatMap { realPath($0.gitDirectory) } == realPath(gitDirectory)
    }

    static func gitDirectory(of root: String, git: [String] = []) async throws -> String {
        let answer = try await checkRaw(git + ["rev-parse", "--git-common-dir"], in: root).stdout
        let directory = RepositoryConfigEntry.absolute(String(decoding: answer.dropLast(), as: UTF8.self), from: root)
        guard FileManager.default.fileExists(atPath: directory) else {
            throw RepositorySetupTrouble.pathOnlyGitKnows(directory)
        }
        return directory
    }

    private static func dormantIncludes(
        of active: [RepositoryConfigEntry], in root: String, git: [String]
    ) async throws -> [RepositoryConfigEntry] {
        var dormant: [RepositoryConfigEntry] = []
        var visited = Set(active.compactMap { $0.file(from: root) })
        var waiting = try active.compactMap { try $0.includedFile(from: root) }
        while let file = waiting.popLast() {
            guard visited.insert(file).inserted, let real = realPath(file) else { continue }
            guard isRegularFile(real) else { throw RepositorySetupTrouble.oddIncludedFile(file) }
            guard visited.count <= mostIncludedFiles else { throw RepositorySetupTrouble.tooManyIncludedFiles }
            let listing = try await checkRaw(
                git + ["config", "--file", file, "--null", "--list", "--show-scope", "--show-origin", "--no-includes"], in: root
            )
            let included = try RepositoryConfigEntry.entries(in: listing.stdout)
            dormant += included
            waiting += try included.compactMap { try $0.includedFile(from: root) }
        }
        return dormant
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func isRegularFile(_ path: String) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        return type == .typeRegular
    }
}
