import Foundation

public struct ProjectScriptQuestion: Sendable, Hashable {
    static let mostCharacters = 4_000
    static let mostLines = 60

    let kind: FolderProgram.Kind
    let items: Set<String>
    let isApproved: Bool
    public let canBeApproved: Bool
    public let text: String

    init?(
        _ kind: FolderProgram.Kind, project: Repo, worktree: String, settings: RepoSettings, record: FolderApprovalRecord
    ) {
        let found = FolderPrograms.script(kind, in: worktree, scriptsOf: project.path, settings: settings)
        guard !found.programs.isEmpty || !found.unreadable.isEmpty else { return nil }
        let findings = found.programs.map(RepositorySetupFinding.init(program:))
        let isDeclined = record.skippedScripts.contains(kind)
        let asking = findings.filter { isDeclined || !record.items.contains($0.item) }
        let whole = (asking.map(\.line) + found.unreadable).joined(separator: "\n")
        self.kind = kind
        items = Set(findings.map(\.item))
        isApproved = asking.isEmpty && found.unreadable.isEmpty
        canBeApproved = found.unreadable.isEmpty && asking.allSatisfy(\.isShownWhole)
            && whole.count <= Self.mostCharacters && whole.count(where: { $0 == "\n" }) <= Self.mostLines
        text = canBeApproved ? whole : (asking.map(\.name) + found.unreadable).joined(separator: "\n")
    }
}

enum ProjectScriptDecision: Sendable {
    case runs(ScriptLaunch?)
    case skipped
    case asks(ProjectScriptQuestion)
}

extension WorkspaceManager {
    func scriptDecision(
        _ kind: FolderProgram.Kind, launch: ScriptLaunch?, workspace: Workspace, repo: Repo
    ) async throws -> ProjectScriptDecision {
        guard let record = try await store.folderApproval(repo.id) else { return .runs(launch) }
        if kind == .archive, record.archivesWithoutScript.contains(workspace.id) { return .skipped }
        let settings = SettingsLoader.load(repo: repo.path)
        let current = ScriptLaunch.resolve(
            text: kind == .setup ? settings.setupScript : settings.archiveScript,
            file: settings.scriptFiles[kind == .setup ? .setup : .archive], repo: repo.path
        )
        switch current {
        case nil, .missing: return .runs(current)
        case .source, .executable: break
        }
        guard let question = ProjectScriptQuestion(
            kind, project: repo, worktree: workspace.path, settings: settings, record: record
        ) else { return .runs(current) }
        if question.isApproved { return .runs(current) }
        return kind == .setup && record.skippedScripts.contains(kind) ? .skipped : .asks(question)
    }

    public func setupQuestion(workspace: Workspace, repo: Repo) async -> ProjectScriptQuestion? {
        guard let record = try? await store.folderApproval(repo.id) else { return nil }
        let question = ProjectScriptQuestion(
            .setup, project: repo, worktree: workspace.path, settings: SettingsLoader.load(repo: repo.path), record: record
        )
        return question?.isApproved == false ? question : nil
    }

    public func approve(_ question: ProjectScriptQuestion, for repo: Repo) async throws {
        guard question.canBeApproved else { return }
        try await store.updateFolderApproval(repo.id) {
            $0.items.formUnion(question.items)
            $0.skippedScripts.remove(question.kind)
        }
    }

    public func leaveOutArchiveScript(of workspace: Workspace) async throws {
        try await store.updateFolderApproval(workspace.repoID) { $0.archivesWithoutScript.insert(workspace.id) }
    }

    public static func setupWaitsForApproval(log: String) -> Bool {
        log.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(setupChangedNote)
    }

    static func setupDidNotRun(log: String) -> Bool {
        let ending = log.suffix(1_000)
        if let interrupted = SetupEvent.runInterrupted.note, ending.contains(interrupted) { return false }
        return [scriptsSkippedNote, setupChangedNote, approvalUnreadNote, scriptMissingNote].contains { ending.contains($0) }
    }
}
