import Foundation

extension Git {
    static func folderSetup(
        of root: String, scriptsOf project: String? = nil, within limits: InnerRepositories.Limits = .init()
    ) async -> RepositoryOwnSetup {
        let project = project ?? root
        async let own = ownSetup(of: root)
        async let inner = innerSetups(of: root, within: limits)
        let programs = await Task.detached(priority: .userInitiated) {
            FolderPrograms(in: root, scriptsOf: project, settings: SettingsLoader.load(repo: project))
        }.value
        let (outer, (nested, unsearched)) = await (own, inner)
        let setups = [outer] + nested
        let known = Set(setups.flatMap(\.programs))
        let further = programs.programs.filter { !known.contains($0) }
        return RepositoryOwnSetup(
            root: root,
            findings: setups.flatMap(\.findings) + further.map(RepositorySetupFinding.init(program:)),
            unreadable: setups.flatMap(\.unreadable) + programs.unreadable + unsearched,
            fingerprint: ContentDigest.of(
                setups.flatMap { [Data($0.root.utf8), Data($0.fingerprint.utf8)] }
                    + programs.programs.map { Data($0.item.utf8) }
            ),
            programs: outer.programs, texts: outer.texts,
            isTooLong: setups.contains(where: \.isTooLong)
        )
    }

    private static func innerSetups(
        of root: String, within limits: InnerRepositories.Limits
    ) async -> (setups: [RepositoryOwnSetup], unreadable: [String]) {
        let found = await InnerRepositories.search(root, within: limits)
        var setups: [RepositoryOwnSetup] = []
        var unreadable = found.unreadable
        var seen = Set((try? await gitDirectory(of: root)).flatMap(realPath).map { [$0] } ?? [])
        for place in found.places {
            let folder = InnerRepositories.path(place, under: root)
            if let pointed = repositoryPaths(in: folder)?.gitDirectory.trimmingCharacters(in: .newlines),
               !FileManager.default.fileExists(atPath: pointed) { continue }
            do {
                let git = await explicitDirectory(folder)
                guard try await isRepositoryItself(folder, git: git) else {
                    if holdsASetup(folder) { unreadable.append("\(place) holds a git setup that git does not recognise") }
                    continue
                }
                guard let shared = realPath(try await gitDirectory(of: folder, git: git)) else { continue }
                let isAnotherWorktree = !seen.insert(shared).inserted
                setups.append(isAnotherWorktree
                    ? await worktreeSetup(of: folder, place: place) : await ownSetup(of: folder, place: place, git: git))
            } catch {
                unreadable.append("\(place): \(error.readableMessage)")
            }
        }
        return (setups, unreadable)
    }

    private static func explicitDirectory(_ folder: String) async -> [String] {
        guard repositoryPaths(in: folder) == nil,
              (try? await checkRaw(["rev-parse", "--absolute-git-dir"], in: folder)) == nil else { return [] }
        return ["--git-dir=\(folder)", "--work-tree=\(folder)"]
    }

    private static func isRepositoryItself(_ folder: String, git: [String]) async throws -> Bool {
        let answer = try await checkRaw(git + ["rev-parse", "--absolute-git-dir"], in: folder).stdout
        guard let answered = realPath(String(decoding: answer.dropLast(), as: UTF8.self)) else { return false }
        return [repositoryPaths(in: folder)?.gitDirectory, folder].compactMap { $0.flatMap(realPath) }.contains(answered)
    }

    private static func holdsASetup(_ folder: String) -> Bool {
        let gitDirectory = repositoryPaths(in: folder)?.gitDirectory ?? folder
        return ["config", "hooks"].contains {
            FileManager.default.fileExists(atPath: (gitDirectory as NSString).appendingPathComponent($0))
        }
    }

    private static func worktreeSetup(of folder: String, place: String) async -> RepositoryOwnSetup {
        do {
            let listing = try await checkRaw(
                ["config", "--null", "--list", "--show-scope", "--show-origin", "--includes"], in: folder
            )
            let active = try RepositoryConfigEntry.entries(in: listing.stdout).filter { $0.scope == "worktree" }
            return RepositoryOwnSetup(root: folder, place: place, active: active, dormant: [], hooks: [], unreadable: [])
        } catch {
            return RepositoryOwnSetup(root: folder, unreadable: "\(place): \(error.readableMessage)")
        }
    }
}
