import CryptoKit
import Foundation

public struct RepositoryOwnSetup: Sendable, Equatable {
    let root: String
    let findings: [RepositorySetupFinding]
    let unreadable: [String]
    let fingerprint: String

    init(root: String, entries: [RepositoryConfigEntry], hooks: [RepositoryHooks], unreadable: [String]) {
        let plain = RepositoryPlainSettings(among: entries)
        let found = hooks.flatMap(\.hooks)
        self.root = root
        self.unreadable = unreadable + hooks.flatMap(\.unreadable)
        findings = entries.filter { !plain.covers($0) }.map(RepositorySetupFinding.init(setting:))
            + found.map(RepositorySetupFinding.init(hook:))
        fingerprint = Self.fingerprint(
            entries.flatMap { [Data($0.origin.utf8), $0.record] }
                + found.flatMap { [Data($0.path.utf8), $0.contents] }
        )
    }

    init(root: String, unreadable: String) {
        self.init(root: root, entries: [], hooks: [], unreadable: [unreadable])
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
            let entries = try await withIncludedFiles(
                try RepositoryConfigEntry.entries(in: listing.stdout).filter(\.isTheRepositorysOwn), of: root
            )
            let common = try await check(["rev-parse", "--git-common-dir"], in: root).trimmed
            let gitDirectory = RepositoryConfigEntry.absolute(common, from: root)
            let configured = entries.filter { $0.name.lowercased() == "core.hookspath" }.compactMap(\.value)
            return RepositoryOwnSetup(
                root: root, entries: entries,
                hooks: [RepositoryHooks(gitHooks: (gitDirectory as NSString).appendingPathComponent("hooks"))]
                    + configured.map { RepositoryHooks(configured: RepositoryConfigEntry.absolute($0, from: root)) },
                unreadable: []
            )
        } catch {
            return RepositoryOwnSetup(root: root, unreadable: error.readableMessage)
        }
    }

    private static func withIncludedFiles(
        _ listed: [RepositoryConfigEntry], of root: String
    ) async throws -> [RepositoryConfigEntry] {
        var entries = listed
        var visited = Set(listed.compactMap { $0.file(from: root) })
        var waiting = listed.compactMap { $0.includedFile(from: root) }
        while let file = waiting.popLast() {
            guard visited.insert(file).inserted, FileManager.default.fileExists(atPath: file) else { continue }
            guard isRegularFile(file) else { throw RepositorySetupTrouble.oddIncludedFile(file) }
            guard visited.count <= mostIncludedFiles else { throw RepositorySetupTrouble.tooManyIncludedFiles }
            let listing = try await checkRaw(
                ["config", "--file", file, "--null", "--list", "--show-scope", "--show-origin", "--no-includes"], in: root
            )
            let included = try RepositoryConfigEntry.entries(in: listing.stdout)
            entries += included
            waiting += included.compactMap { $0.includedFile(from: root) }
        }
        return entries
    }

    private static func isRegularFile(_ path: String) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        return type == .typeRegular
    }
}
