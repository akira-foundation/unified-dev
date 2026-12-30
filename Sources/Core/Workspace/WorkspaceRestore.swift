import Foundation

public enum WorkspaceRestoreRefusal: Error, CustomStringConvertible, Sendable, Equatable {
    case branchGone(branch: String)
    case remoteUnreachable(branch: String, remote: String)

    public var description: String {
        switch self {
        case .branchGone(let branch):
            "the branch \(branch) no longer exists here or on its configured remote"
        case let .remoteUnreachable(branch, remote):
            "the branch \(branch) could not be fetched from \(remote) to confirm whether it is gone"
        }
    }
}

public enum RestoreSource: Sendable, Equatable {
    case localBranch
    case remoteBranch(ref: String)
    case baseBranch
    case unconfirmed(remote: String)
    case gone

    public var canRebuild: Bool {
        switch self {
        case .localBranch, .remoteBranch, .baseBranch: true
        case .unconfirmed, .gone: false
        }
    }

    public var offersRestore: Bool { self != .gone }

    public var isSettled: Bool {
        if case .unconfirmed = self { return false }
        return true
    }

    public static func find(branch: String, base: String, in repo: String, fetching: Bool) async -> RestoreSource {
        if await Git.branchExists(branch, in: repo) { return .localBranch }

        guard let configured = try? await Git.remoteNames(of: repo) else {
            return fetching ? .unconfirmed(remote: unnamedRemote) : .gone
        }
        let publish = (try? await Git.repositoryContext(in: repo, baseBranch: base, branch: branch))?.publishRemote
        var unanswered: String?
        for remote in askingOrder(publish: publish, configured: configured) {
            let ref = "refs/remotes/\(remote)/\(branch)"
            let fetchFailed = fetching ? !(await Git.fetch(branch, in: repo, remote: remote)) : false
            if await Git.revision(of: ref, in: repo) != nil, unanswered == nil || !fetchFailed {
                return .remoteBranch(ref: ref)
            }
            guard fetchFailed, unanswered == nil else { continue }
            if await Git.remoteHasBranch(branch, remote: remote, in: repo) != false {
                unanswered = await shownName(of: remote, in: repo)
            }
        }
        return unanswered.map { .unconfirmed(remote: $0) } ?? .gone
    }

    static func askingOrder(publish: String?, configured: [String]) -> [String] {
        var order: [String] = []
        for remote in [publish, Git.primaryRemote(of: configured)].compactMap({ $0 }) + configured.sorted()
        where configured.contains(remote) && !remote.hasPrefix("-") && !order.contains(remote) {
            order.append(remote)
        }
        return order
    }

    static let unnamedRemote = "its remote"

    static func shownRemote(inRef ref: String) -> String? {
        let prefix = "refs/remotes/"
        guard ref.hasPrefix(prefix), let name = ref.dropFirst(prefix.count).split(separator: "/").first else { return nil }
        return name.contains { "@:".contains($0) } ? unnamedRemote : String(name)
    }

    static func shownName(of remote: String, in repo: String) async -> String {
        let configured = ((try? await Git.remoteNames(of: repo)) ?? []).contains(remote)
        let plain = !remote.contains { "@:/".contains($0) }
        return configured && plain ? remote : unnamedRemote
    }

    public static func of(hasLocalBranch: Bool, remoteRef: String?) -> RestoreSource {
        if hasLocalBranch { return .localBranch }
        if let remoteRef, !remoteRef.isEmpty { return .remoteBranch(ref: remoteRef) }
        return .gone
    }

    public func explanation(branch: String, remote: String = Git.remote) -> String {
        switch self {
        case .localBranch:
            """
            The branch \(branch) is still here, so the worktree can be built from it again with \
            every commit in place.
            """
        case .remoteBranch(let ref):
            """
            The branch \(branch) is gone from this Mac, but the copy of it last fetched from \
            \(Self.shownRemote(inRef: ref) ?? remote) is still here, so the worktree can be cut again \
            from that.
            """
        case .baseBranch:
            """
            The branch \(branch) is gone from this Mac and from every remote of this project, so a \
            new branch of that name is cut from the branch it was based on. Commits that were only on the old branch \
            are not in it.
            """
        case .unconfirmed(let unconfirmedRemote):
            """
            The branch \(branch) is gone from this Mac, and Unified Dev could not fetch it from \
            \(unconfirmedRemote), so it cannot tell what the branch holds there. Nothing was cut from \
            the base branch, because the branch on \(unconfirmedRemote) may still hold commits. Check \
            the network connection and the remote's address and access, then try again.
            """
        case .gone:
            """
            The branch \(branch) no longer exists here or on any remote of this project, so there is \
            nothing left to build a worktree from and this workspace cannot be worked in again. Everything it \
            said is still here to read.
            """
        }
    }
}

public enum WorktreePath {
    public static func preferred(
        branch: String, project: String, profileFolder: String, under root: URL
    ) -> String {
        let directoryName = branch.replacingOccurrences(of: "/", with: "-")
        return root
            .appendingPathComponent(profileFolder, isDirectory: true)
            .appendingPathComponent(project, isDirectory: true)
            .appendingPathComponent(directoryName)
            .path
    }

    public static func free(preferred: String, isOccupied: (String) -> Bool) -> String {
        var candidate = preferred
        var suffix = 2
        while isOccupied(candidate) {
            candidate = "\(preferred)-\(suffix)"
            suffix += 1
        }
        return candidate
    }
}

public struct RestoreOutcome: Sendable, Equatable {
    public var workspace: Workspace
    public var source: RestoreSource
    public var relocatedFrom: String?

    public init(workspace: Workspace, source: RestoreSource, relocatedFrom: String? = nil) {
        self.workspace = workspace
        self.source = source
        self.relocatedFrom = relocatedFrom
    }
}

public extension WorkspaceSafetyReport {
    var isRestorableFromBranch: Bool {
        preservedFolderPath == nil
            && !hasUncommittedChanges
            && untrackedFiles.isEmpty
            && modifiedIgnoredFiles.isEmpty
            && detachedCommits == 0
    }
}

public extension WorkspaceManager {
    func canRestore(workspace: Workspace, repo: Repo) async -> Bool {
        guard !FileManager.default.fileExists(atPath: workspace.path) else { return false }
        return await Git.branchExists(workspace.branch, in: repo.path)
    }

    func restoreSource(workspace: Workspace, repo: Repo) async -> RestoreSource {
        await RestoreSource.find(
            branch: workspace.branch, base: workspace.baseBranch, in: repo.path, fetching: true
        )
    }

    @discardableResult
    func recreateWorktree(workspace: Workspace, repo: Repo) async throws -> RestoreOutcome {
        let source = await restoreSource(workspace: workspace, repo: repo)
        return try await restore(workspace: workspace, repo: repo, from: source == .gone ? .baseBranch : source)
    }

    @discardableResult
    func restore(workspace: Workspace, repo: Repo) async throws -> RestoreOutcome {
        try await restore(
            workspace: workspace,
            repo: repo,
            from: await restoreSource(workspace: workspace, repo: repo)
        )
    }

    @discardableResult
    func restore(
        workspace: Workspace, repo: Repo, from source: RestoreSource
    ) async throws -> RestoreOutcome {
        let repositoryKey = Git.repositoryPaths(in: repo.path)?.commonDirectory
            ?? URL(fileURLWithPath: repo.path).resolvingSymlinksInPath().standardized.path
        return try await WorktreeCutQueue.shared.cut(in: repositoryKey) {
            try await rebuild(workspace: workspace, repo: repo, from: source)
        }
    }

    private func rebuild(
        workspace: Workspace, repo: Repo, from source: RestoreSource
    ) async throws -> RestoreOutcome {
        if case .unconfirmed(let remote) = source {
            throw WorkspaceRestoreRefusal.remoteUnreachable(branch: workspace.branch, remote: remote)
        }
        guard source.canRebuild else {
            throw WorkspaceRestoreRefusal.branchGone(branch: workspace.branch)
        }

        let path = WorktreePath.free(preferred: workspace.path) {
            FileManager.default.fileExists(atPath: $0)
        }

        let base: String
        switch source {
        case .remoteBranch(let ref): base = ref
        case .baseBranch: base = try await Self.startPoint(of: workspace.baseBranch, in: repo.path)
        case .localBranch, .unconfirmed, .gone: base = workspace.baseBranch
        }

        try await Git.addWorktree(
            repo: repo.path, path: path, branch: workspace.branch, base: base,
            replacingPrunableWorktreeAt: workspace.path
        )

        let settings = SettingsLoader.load(repo: repo.path)
        try copyFiles(settings.filesToCopy, from: repo.path, to: path)
        let needsSetup = settings.setupScript != nil || Git.hasSubmodules(in: path)

        try await store.recordPullRequestSeenOpen(nil, workspaceID: workspace.id)
        try await store.forgetPullRequestRecord(workspaceID: workspace.id)
        let updated = try await store.update(workspaceID: workspace.id) {
            $0.restore(to: path, hasSetupScript: needsSetup)
        }
        guard let restored = updated else { throw WorkspaceError.workspaceGone(workspace.name) }

        await bringProjectBack(repo.id)

        return RestoreOutcome(
            workspace: restored,
            source: source,
            relocatedFrom: path == workspace.path ? nil : workspace.path
        )
    }
}
