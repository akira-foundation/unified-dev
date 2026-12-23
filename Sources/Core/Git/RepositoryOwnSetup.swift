import CryptoKit
import Foundation

public struct RepositoryOwnSetup: Sendable, Equatable {
    let root: String
    let findings: [RepositorySetupFinding]
    let isTooLong: Bool
    let unreadable: [String]
    let fingerprint: String

    init(
        root: String, active: [RepositoryConfigEntry], dormant: [RepositoryConfigEntry],
        hooks: [RepositoryHooks], unreadable: [String]
    ) {
        let plain = RepositoryPlainSettings(among: active)
        let entries = active + dormant
        let asking = entries.filter { !plain.covers($0) }
        let found = hooks.flatMap(\.hooks)
        isTooLong = asking.reduce(0) { $0 + $1.record.count } > RepositorySetupQuestion.mostCharacters
        self.root = root
        self.unreadable = unreadable + hooks.flatMap(\.unreadable)
        findings = (isTooLong ? [] : asking).map(RepositorySetupFinding.init(setting:))
            + found.map(RepositorySetupFinding.init(hook:))
        fingerprint = Self.fingerprint(
            entries.flatMap { [Data($0.origin.utf8), $0.record] }
                + found.flatMap { [Data($0.path.utf8), $0.contents] }
        )
    }

    init(root: String, unreadable: String) {
        self.init(root: root, active: [], dormant: [], hooks: [], unreadable: [unreadable])
    }

    private static func fingerprint(_ parts: [Data]) -> String {
        var hash = SHA256()
        for part in parts {
            hash.update(data: Data("\(part.count):".utf8))
            hash.update(data: part)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Git {
    private static let mostIncludedFiles = 32

    static func ownSetup(of root: String) async -> RepositoryOwnSetup {
        do {
            let listing = try await checkRaw(
                ["config", "--null", "--list", "--show-scope", "--show-origin", "--includes"], in: root
            )
            let active = try RepositoryConfigEntry.entries(in: listing.stdout).filter(\.isTheRepositorysOwn)
            let dormant = try await dormantIncludes(of: active, in: root)
            let gitDirectory = try await gitDirectory(of: root)
            let configured = (active + dormant).filter { $0.name.lowercased() == "core.hookspath" }.compactMap(\.value)
            return try RepositoryOwnSetup(
                root: root, active: active, dormant: dormant + RepositoryLegacyRemotes.entries(in: gitDirectory),
                hooks: [RepositoryHooks(gitHooks: (gitDirectory as NSString).appendingPathComponent("hooks"))]
                    + configured.map { RepositoryHooks(configured: try RepositoryConfigEntry.openable($0, from: root)) },
                unreadable: []
            )
        } catch {
            return RepositoryOwnSetup(root: root, unreadable: error.readableMessage)
        }
    }

    private static func gitDirectory(of root: String) async throws -> String {
        let answer = try await checkRaw(["rev-parse", "--git-common-dir"], in: root).stdout
        let directory = RepositoryConfigEntry.absolute(String(decoding: answer.dropLast(), as: UTF8.self), from: root)
        guard FileManager.default.fileExists(atPath: directory) else {
            throw RepositorySetupTrouble.pathOnlyGitKnows(directory)
        }
        return directory
    }

    private static func dormantIncludes(
        of active: [RepositoryConfigEntry], in root: String
    ) async throws -> [RepositoryConfigEntry] {
        var dormant: [RepositoryConfigEntry] = []
        var visited = Set(active.compactMap { $0.file(from: root) })
        var waiting = try active.compactMap { try $0.includedFile(from: root) }
        while let file = waiting.popLast() {
            guard visited.insert(file).inserted, let real = realPath(file) else { continue }
            guard isRegularFile(real) else { throw RepositorySetupTrouble.oddIncludedFile(file) }
            guard visited.count <= mostIncludedFiles else { throw RepositorySetupTrouble.tooManyIncludedFiles }
            let listing = try await checkRaw(
                ["config", "--file", file, "--null", "--list", "--show-scope", "--show-origin", "--no-includes"], in: root
            )
            let included = try RepositoryConfigEntry.entries(in: listing.stdout)
            dormant += included
            waiting += try included.compactMap { try $0.includedFile(from: root) }
        }
        return dormant
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func isRegularFile(_ path: String) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        return type == .typeRegular
    }
}
