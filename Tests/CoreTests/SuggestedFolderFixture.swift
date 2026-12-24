import Foundation
import Testing
@testable import Core

struct SuggestedFolderFixture {
    let repo: PlainRepository
    let manager: WorkspaceManager
    let suggestion: WorkSuggestion
    let marker = TestScratch.unique("marker")

    var store: Store { manager.store }
    var ran: Bool { FileManager.default.fileExists(atPath: marker) }
    var touch: String { "touch '\(marker)'" }

    init(_ label: String) async throws {
        repo = try await PlainRepository()
        let fixture = try await WorkSuggestionLaunchFixture.make(label)
        manager = WorkspaceManager(
            store: fixture.store,
            workspacesRoot: URL(fileURLWithPath: TestScratch.unique("workspaces"), isDirectory: true)
        )
        suggestion = try await fixture.suggest(target: .folder(repo.path))
    }

    func cleanUp() { repo.cleanUp() }

    func project() async throws -> Repo? {
        let folder = URL(fileURLWithPath: repo.path).lastPathComponent
        return try await store.repos().first { $0.name == folder }
    }

    func workspace() async throws -> Workspace? {
        guard let project = try await project() else { return nil }
        return try await store.workspaces(repoID: project.id).first
    }

    func press(
        approving approval: RepositorySetupApproval? = nil, meanwhile: @escaping @Sendable () async throws -> Void = {}
    ) async -> WorkSuggestionLaunch.Outcome {
        let manager = manager
        let launch = WorkSuggestionLaunch(
            start: { order, project, _, origin in
                try await meanwhile()
                let started = try await manager.start(WorkspaceStartRequest(
                    repo: project, prompt: order.prompt, origin: origin, name: order.name,
                    opensSession: false, setupPolicy: .run
                ))
                return StartedWorkspaceSummary(
                    workspaceID: started.workspace.id, name: started.workspace.name,
                    branch: started.workspace.branch, path: started.workspace.path
                )
            },
            crew: { _, _, _ in .refused("No subagent was expected.") },
            admit: { await WorkSuggestionLaunch.admit($0, profileID: .initial, approving: approval, with: manager) }
        )
        return await launch.launch(suggestion.id, as: .newWorkspace, store: store)
    }

    func pressTwice(
        meanwhile: @escaping @Sendable () async throws -> Void = {}
    ) async throws -> WorkSuggestionLaunch.Outcome {
        let question = try #require(await press().question)
        return await press(approving: question.approval, meanwhile: meanwhile)
    }

    func addInnerRepository(_ place: String, configuring setting: [String] = []) async throws {
        let path = "\(repo.path)/\(place)"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q"], cwd: path)
        if !setting.isEmpty { try await Shell.check("git", ["config"] + setting, cwd: path) }
    }
}

extension WorkSuggestionLaunch.Outcome {
    var refusal: String? {
        if case .refused(let sentence) = self { sentence } else { nil }
    }

    var shown: String { question?.findings.map(\.line).joined(separator: "\n") ?? "" }
}

extension PlainRepository {
    func git(_ arguments: String...) async throws {
        try await Shell.check("git", arguments, cwd: path)
    }

    func commitEverything() async throws {
        try await git("add", "-A")
        try await git(
            "-c", "user.name=Unified Dev Test", "-c", "user.email=test@unifieddev.local",
            "-c", "commit.gpgsign=false", "commit", "-q", "-m", "More"
        )
    }
}
