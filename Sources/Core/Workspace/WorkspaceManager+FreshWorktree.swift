import Foundation

struct FreshWorktree: Sendable {
    enum BranchOrigin: Sendable {
        case existing
        case created(String, at: String?)
        case fetched(String)
    }

    let path: String
    let origin: BranchOrigin
}

extension WorkspaceManager {
    static let asCreated: @Sendable (Workspace) async throws -> Workspace = { $0 }

    func freshWorktree(of repo: Repo, at path: String, onCreated branch: String) async -> FreshWorktree {
        let start = await Git.revision(of: "refs/heads/\(branch)", in: repo.path)
        return FreshWorktree(path: path, origin: .created(branch, at: start))
    }

    func freshWorktree(
        of repo: Repo, at path: String, opening checkout: WorkspaceCheckout, on branch: String, taken: Set<String>
    ) async throws -> FreshWorktree {
        let existed = if taken.contains(branch) { true } else { await Git.branchExists(branch, in: repo.path) }
        guard !existed else { return FreshWorktree(path: path, origin: .existing) }
        switch checkout {
        case .pullRequest:
            return FreshWorktree(path: path, origin: .fetched(branch))
        case .branch(let listed):
            try await Git.createTrackingBranch(branch, in: repo.path, remote: listed.remoteName)
            return await freshWorktree(of: repo, at: path, onCreated: branch)
        }
    }

    func filling<Filled>(
        _ fresh: FreshWorktree, of repo: Repo, _ work: () async throws -> Filled
    ) async throws -> Filled {
        do {
            return try await work()
        } catch {
            await discard(fresh, of: repo)
            throw error
        }
    }

    func register(
        _ workspace: Workspace, settling: (Workspace) async throws -> Workspace
    ) async throws -> Workspace {
        let stored = try await store.upsert(workspace)
        do {
            return try await settling(stored)
        } catch {
            try? await store.deleteWorkspace(id: stored.id)
            throw error
        }
    }

    private func discard(_ fresh: FreshWorktree, of repo: Repo) async {
        let fetched = await Git.revision(of: "FETCH_HEAD", in: fresh.path)
        let checkedOut = Git.headBranch(in: fresh.path)
        await discardFreshWorktree(of: repo, at: fresh.path)
        switch fresh.origin {
        case .existing:
            return
        case .created(let branch, let start):
            await Git.deleteBranch(branch, in: repo.path, unlessItHoldsMoreThan: start.map { [$0] } ?? [])
        case .fetched(let branch):
            let tip = await Git.revision(of: "refs/heads/\(branch)", in: repo.path)
            guard checkedOut == branch || (fetched != nil && tip == fetched) else { return }
            await Git.deleteBranch(branch, in: repo.path, unlessItHoldsMoreThan: fetched.map { [$0] } ?? [])
        }
    }
}
