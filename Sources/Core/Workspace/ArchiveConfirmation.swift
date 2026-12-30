import Foundation

public struct ArchiveHazards: Sendable, Hashable {
    public var isAgentMidTurn: Bool
    public var isPullRequestMerged: Bool
    public var mergedPullRequestHead: String?
    public var isDeletingBranch: Bool
    public var canvasLosses: [String]
    public var arePullRequestsUnchecked: Bool

    public init(
        isAgentMidTurn: Bool = false,
        isPullRequestMerged: Bool = false,
        mergedPullRequestHead: String? = nil,
        isDeletingBranch: Bool = false,
        canvasLosses: [String] = [],
        arePullRequestsUnchecked: Bool = false
    ) {
        self.isAgentMidTurn = isAgentMidTurn
        self.isPullRequestMerged = isPullRequestMerged
        self.mergedPullRequestHead = mergedPullRequestHead
        self.isDeletingBranch = isDeletingBranch
        self.canvasLosses = canvasLosses
        self.arePullRequestsUnchecked = arePullRequestsUnchecked
    }

    public var liveLosses: [String] {
        let turn = isAgentMidTurn
            ? ["the turn an agent in this workspace has not finished, which is not in git yet"]
            : []
        return turn + canvasLosses
    }
}

public struct ArchiveRequest: Identifiable, Sendable, Equatable {
    public enum Severity: Sendable, Hashable {
        case routine
        case worthMentioning
        case destructive
    }

    public var workspace: Workspace
    public var report: WorkspaceSafetyReport
    public var deleteBranch: Bool?
    public var problem: String?
    public var hazards: ArchiveHazards
    public var isChecking: Bool
    public var stoppedCommands: [Subagent]

    public var id: WorkspaceID { workspace.id }

    public init(
        workspace: Workspace,
        report: WorkspaceSafetyReport,
        deleteBranch: Bool? = nil,
        problem: String? = nil,
        hazards: ArchiveHazards = ArchiveHazards(),
        isChecking: Bool = false,
        stoppedCommands: [Subagent] = []
    ) {
        self.workspace = workspace
        self.report = report
        self.deleteBranch = deleteBranch
        self.problem = problem
        self.hazards = hazards
        self.isChecking = isChecking
        self.stoppedCommands = stoppedCommands
    }

    public static func checking(
        workspace: Workspace, hazards: ArchiveHazards, unsavedFiles: [String] = []
    ) -> ArchiveRequest {
        var known = WorkspaceSafetyReport()
        known.unsavedFiles = unsavedFiles
        return ArchiveRequest(
            workspace: workspace,
            report: known,
            hazards: hazards,
            isChecking: true
        )
    }

    public var losses: [String] {
        hazards.liveLosses + report.irreversibleLosses(
            deletingBranch: hazards.isDeletingBranch,
            isPullRequestMerged: hazards.isPullRequestMerged
        )
    }

    public var notes: [String] {
        isChecking ? [] : report.ignoredFileNotes
    }

    public var refusal: String {
        ArchiveNotice.afterFailing(refusalReason, stopping: stoppedCommands)
    }

    private var refusalReason: String {
        if let problem { return problem }
        let reasons = losses + notes
        if reasons.isEmpty, hazards.arePullRequestsUnchecked {
            return "\(OpenPullRequestStanding.uncheckedSentence) Confirm this archive in Unified Dev."
        }
        guard !reasons.isEmpty else { return "Confirm this archive in Unified Dev." }
        return "Archiving would discard \(reasons.joined(separator: "; ")). Resolve this or review it in Unified Dev."
    }

    public var severity: Severity {
        if problem != nil { return .destructive }
        if !losses.isEmpty { return .destructive }
        return notes.isEmpty && !hazards.arePullRequestsUnchecked ? .routine : .worthMentioning
    }

    public var isDestructive: Bool { severity == .destructive }

    public var isDeletionRequested: Bool { deleteBranch ?? hazards.isDeletingBranch }

    public func deletesBranch(archivingWith fresh: WorkspaceSafetyReport?) -> Bool {
        guard isDeletionRequested, let fresh else { return false }
        guard isChecking else { return true }
        return fresh.commitsLostWithBranch(
            deletingBranch: true, isPullRequestMerged: hazards.isPullRequestMerged
        ) == 0
    }

    public static let uncheckedOnConfirming =
        "Unified Dev could not check this workspace again for work written since you were asked."

    public static let checkingSentence =
        "Unified Dev is checking this workspace for work that is not in git yet."

    public func reconfirmation(isAgentMidTurn: Bool, report fresh: WorkspaceSafetyReport?) -> ArchiveRequest? {
        guard !hazards.isAgentMidTurn else { return nil }
        var now = hazards
        now.isAgentMidTurn = isAgentMidTurn
        guard var fresh else {
            guard problem == nil || isAgentMidTurn else { return nil }
            return ArchiveRequest(
                workspace: workspace, report: report, deleteBranch: deleteBranch,
                problem: problem ?? Self.uncheckedOnConfirming, hazards: now, stoppedCommands: stoppedCommands
            )
        }
        fresh.archiveScriptHasRun = report.archiveScriptHasRun
        let atRisk = isAgentMidTurn || fresh.putsMoreAtRisk(
            than: report, deletingBranch: now.isDeletingBranch, isPullRequestMerged: now.isPullRequestMerged
        )
        guard atRisk else { return nil }
        return ArchiveRequest(
            workspace: workspace, report: fresh, deleteBranch: deleteBranch, hazards: now, stoppedCommands: stoppedCommands
        )
    }

    func askingWithoutPullRequests(report fresh: WorkspaceSafetyReport?) -> ArchiveRequest {
        var unchecked = hazards
        unchecked.arePullRequestsUnchecked = true
        var next = fresh ?? report
        next.archiveScriptHasRun = report.archiveScriptHasRun || next.archiveScriptHasRun
        return ArchiveRequest(
            workspace: workspace, report: next, deleteBranch: deleteBranch,
            problem: fresh == nil ? problem ?? Self.uncheckedOnConfirming : problem,
            hazards: unchecked, stoppedCommands: stoppedCommands
        )
    }

    public func reportForArchiving(fresh: WorkspaceSafetyReport?) -> WorkspaceSafetyReport? {
        if isChecking { return fresh }
        guard problem == nil else { return nil }
        return report
    }

    public func lossesShown(fresh: WorkspaceSafetyReport?) -> WorkspaceSafetyReport? {
        if isChecking { return fresh }
        guard problem == nil || fresh != nil else { return nil }
        return report
    }

    public var confirmLabel: String {
        guard isChecking else { return isDestructive ? "Archive and lose that work" : "Archive" }
        return isDestructive ? "Archive anyway and lose that work" : "Archive anyway"
    }

    public var cancelLabel: String { "Keep the workspace" }

    private var branchFate: String {
        guard hazards.isDeletingBranch else { return "kept." }
        guard isChecking else { return "deleted too." }
        return "deleted too, unless the check finds commits on it that exist nowhere else or cannot finish."
    }

    public var message: String {
        var text = "\u{201C}\(workspace.name)\u{201D}\n\n"
        if let path = report.preservedFolderPath {
            text += "Git no longer recognises this folder as a worktree. "
            text += "The folder at \(path) and the branch are kept. The archive script is skipped."
        } else {
            text += "The worktree is deleted and the branch is \(branchFate)"
        }
        text += " The workspace moves to Archived."

        if isChecking {
            text += "\n\n\(Self.checkingSentence)"
        }

        if hazards.isPullRequestMerged, !isDestructive,
           report.commitsLostWithBranch(deletingBranch: true, isPullRequestMerged: true) == 0 {
            text += " Its pull request is merged, so the branch\u{2019}s work is already on the "
            text += "default branch."
        }

        let losses = losses
        if !losses.isEmpty {
            text += "\n\nThis would lose:\n"
            text += losses.map { "\u{2022} \($0)" }.joined(separator: "\n")
        }

        let notes = notes
        if !notes.isEmpty {
            text += "\n\nAlso in the worktree, ignored by git and so in no commit by design:\n"
            text += notes.map { "\u{2022} \($0)" }.joined(separator: "\n")
        }

        if hazards.arePullRequestsUnchecked {
            text += "\n\n\(OpenPullRequestStanding.uncheckedSentence)"
        }

        if let problem {
            text += "\n\n\(problem)"
        }

        if let stopped = BackgroundWork.stopped(stoppedCommands) {
            text += "\n\n\(stopped)"
        }
        return text
    }
}

extension WorkspaceSafetyReport {
    func putsMoreAtRisk(than shown: WorkspaceSafetyReport, deletingBranch: Bool, isPullRequestMerged: Bool) -> Bool {
        let lostWithBranch = { (report: WorkspaceSafetyReport) -> Int in
            report.commitsLostWithBranch(deletingBranch: deletingBranch, isPullRequestMerged: isPullRequestMerged)
        }
        let namedWithBranch = { (report: WorkspaceSafetyReport) -> Set<String> in
            report.shasLostWithBranch(deletingBranch: deletingBranch, isPullRequestMerged: isPullRequestMerged)
        }
        return putsMoreOfTheWorkingCopyAtRisk(than: shown)
            || lostWithBranch(self) > lostWithBranch(shown)
            || !namedWithBranch(self).isSubset(of: namedWithBranch(shown))
    }

    func putsMoreOfTheWorkingCopyAtRisk(than shown: WorkspaceSafetyReport) -> Bool {
        (hasUncommittedChanges && !shown.hasUncommittedChanges)
            || !Set(untrackedFiles).isSubset(of: shown.untrackedFiles)
            || !Set(modifiedIgnoredFiles).isSubset(of: shown.modifiedIgnoredFiles)
            || detachedCommits > shown.detachedCommits
            || !detachedSHAs.isSubset(of: shown.detachedSHAs)
            || !Set(unsavedFiles).isSubset(of: shown.unsavedFiles)
    }
}
