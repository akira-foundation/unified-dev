import Foundation

extension Git {
    static func captureSnapshot(
        in worktree: String, sessionID: SessionID, unlessUnchangedSince previous: GitSnapshot?
    ) async throws -> GitSnapshot {
        let gitDirectory = try await snapshotGitDirectory(worktree)
        if let previous,
           let reused = await reuseSnapshot(previous, in: worktree, gitDirectory: gitDirectory, sessionID: sessionID) {
            return reused
        }
        return try await captureSnapshot(in: worktree, gitDirectory: gitDirectory, sessionID: sessionID)
    }

    private static func reuseSnapshot(
        _ previous: GitSnapshot, in worktree: String, gitDirectory: String, sessionID: SessionID
    ) async -> GitSnapshot? {
        guard (try? validateSnapshot(previous)) != nil, let indexWasPresent = previous.indexWasPresent else { return nil }
        let indexPath = (gitDirectory as NSString).appendingPathComponent("index")
        let cache = SnapshotReuseCache(gitDirectory: gitDirectory, sessionID: sessionID, snapshotID: previous.id)
        guard !FileManager.default.fileExists(atPath: indexPath + ".lock"), cache.hasWorkIndex,
              cache.matchesIndex(at: indexPath, wasPresent: indexWasPresent),
              await worktreeMatches(cache.workIndex, in: worktree) else { return nil }
        let snapshot = GitSnapshot(sessionID: sessionID, indexWasPresent: indexWasPresent)
        let refs = [
            (snapshot.rawIndexRef, previous.rawIndexRef), (snapshot.indexRef, previous.indexRef),
            (snapshot.worktreeRef, previous.worktreeRef),
        ].map { "create \($0) \($1)\n" }.joined()
        do {
            _ = try await snapshotBytes(["update-ref", "--stdin"], in: worktree, stdin: Data(refs.utf8))
        } catch {
            await Task.detached { try? await deleteSnapshot(snapshot, in: worktree) }.value
            return nil
        }
        cache.move(to: snapshot.id)
        return snapshot
    }

    private static func worktreeMatches(_ workIndex: String, in worktree: String) async -> Bool {
        async let changes = snapshotBytes(
            ["-c", "core.ignorecase=false", "ls-files", "--modified", "--others", "--exclude-standard", "-z"],
            in: worktree, index: workIndex
        )
        async let ignoredInWork = snapshotBytes(
            ["ls-files", "--cached", "--ignored", "--exclude-standard", "-z"], in: worktree, index: workIndex
        )
        async let ignoredInIndex = snapshotBytes(
            ["ls-files", "--cached", "--ignored", "--exclude-standard", "-z"], in: worktree
        )
        guard let changes = try? await changes, let ignoredInWork = try? await ignoredInWork,
              let ignoredInIndex = try? await ignoredInIndex,
              FileManager.default.fileExists(atPath: workIndex) else { return false }
        return changes.isEmpty && ignoredInWork == ignoredInIndex
    }
}
