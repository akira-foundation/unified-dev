import Foundation

public struct FolderSetupChanged: Error, LocalizedError, Sendable, Equatable {
    let refusal: WorkSuggestionRefusal

    public var errorDescription: String? { WorkSuggestionWording.folderSetupChanged }
}

struct FolderStartGate: Sendable {
    let setup: RepositoryOwnSetup
    let record: FolderApprovalRecord

    static func opened(for repo: Repo, record: FolderApprovalRecord) async throws -> FolderStartGate {
        let setup = await Git.folderSetup(of: repo.path)
        let gate = FolderStartGate(setup: setup, record: record)
        guard setup.fingerprint != record.fingerprint else { return gate }
        if let refusal = setup.refusal(approving: gate.staleApproval) { throw FolderSetupChanged(refusal: refusal) }
        return FolderStartGate(setup: setup, record: FolderApprovalRecord(approving: nil, of: setup))
    }

    private var staleApproval: RepositorySetupApproval {
        RepositorySetupApproval(root: "", fingerprint: "")
    }

    static let withoutHooks = ["-c", "core.hooksPath=/dev/null"]

    func runCheckoutHook(in worktree: String) async throws {
        let head = try await Git.check(["rev-parse", "HEAD"], in: worktree).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let none = String(repeating: "0", count: head.count)
        try await Git.check(["hook", "run", "--ignore-missing", "post-checkout", "--", none, head, "1"], in: worktree)
    }

    func checkStart(at commit: String) async throws {
        let own = await Git.ownSetup(of: setup.root)
        if let refusal = own.refusalToShow { throw FolderSetupChanged(refusal: refusal) }
        guard own.items.isSubset(of: record.items) else {
            throw FolderSetupChanged(refusal: WorkSuggestionRefusal(WorkSuggestionWording.setupAsksFirst))
        }
        let there = try await Git.programs(namedBy: own.texts, at: commit, in: setup.root)
        guard there.unreadable.isEmpty else { throw unreadable(there.unreadable) }
        let changed = there.programs.map(RepositorySetupFinding.init(program:)).filter { !record.items.contains($0.item) }
        guard changed.isEmpty else { throw asking(about: changed, beside: setup) }
    }

    func checkWorktree(_ path: String) async throws {
        let there = await Git.folderSetup(of: path, scriptsOf: setup.root)
        if let refusal = there.refusalToShow(for: setup.root) { throw FolderSetupChanged(refusal: refusal) }
        guard !there.items.isSubset(of: record.items) else { return }
        let here = await Git.folderSetup(of: setup.root)
        if let refusal = here.refusalToShow { throw FolderSetupChanged(refusal: refusal) }
        throw asking(about: there.findings.filter { !record.items.contains($0.item) }, beside: here)
    }

    func fillSubmodules(of path: String) async throws {
        do {
            _ = try await Git.initialiseSubmodules(in: path, configuration: Self.withoutHooks)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw unreadable([WorkSuggestionWording.submodulesNotFetched])
        }
    }

    private func unreadable(_ reasons: [String]) -> FolderSetupChanged {
        FolderSetupChanged(refusal: WorkSuggestionRefusal(
            WorkSuggestionWording.unreadableSetup(setup.root, reasons, beside: [])
        ))
    }

    private func asking(about changed: [RepositorySetupFinding], beside here: RepositoryOwnSetup) -> FolderSetupChanged {
        let further = changed.filter { !here.items.contains($0.item) }.map { $0.placed(in: WorkSuggestionWording.newWorktree) }
        let whole = RepositoryOwnSetup(
            root: here.root, findings: here.findings + further, unreadable: [], fingerprint: here.fingerprint,
            programs: here.programs, texts: here.texts
        )
        if let refusal = whole.refusalToShow { return FolderSetupChanged(refusal: refusal) }
        let question = RepositorySetupQuestion(
            findings: whole.findings, reason: .newWorktree,
            approval: RepositorySetupApproval(
                root: here.root, fingerprint: nil, items: record.items.union(whole.items)
            )
        )
        return FolderSetupChanged(
            refusal: WorkSuggestionRefusal(WorkSuggestionWording.setupAsksFirst, question: question)
        )
    }
}

extension WorkspaceManager {
    func folderGate(
        for repo: Repo, origin: WorkspaceOrigin, checkout: WorkspaceCheckout?
    ) async throws -> FolderStartGate? {
        guard let record = try await store.folderApproval(repo.id), record.awaitsFirstStart else { return nil }
        guard origin != .user else { return nil }
        guard checkout == nil else {
            throw FolderSetupChanged(refusal: WorkSuggestionRefusal(WorkSuggestionWording.folderSetupChanged))
        }
        return try await .opened(for: repo, record: record)
    }

    func checkFilledWorktree(_ path: String, against gate: FolderStartGate?, of repo: Repo) async throws {
        guard let gate else { return }
        do {
            try await gate.fillSubmodules(of: path)
            try await gate.checkWorktree(path)
        } catch {
            try? FileManager.default.removeItem(atPath: path)
            throw error
        }
        try await gate.runCheckoutHook(in: path)
        try await store.updateFolderApproval(repo.id) { $0 = gate.record }
    }

    func settleFolderStart(of repo: Repo) async throws {
        try await store.updateFolderApproval(repo.id) { $0.awaitsFirstStart = false }
    }
}
