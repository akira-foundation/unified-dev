public enum MergeArchiveSettlement: Sendable, Equatable {
    case notWaiting
    case stopWaiting
    case keepWaiting
    case waitForUnsavedText([String])
    case archive(WorkspacePullRequestRecord.Merge)

    public static func decide(
        _ record: WorkspacePullRequestRecord,
        workspaceBranch: String,
        isEnabled: Bool,
        pullRequests: OpenPullRequestStanding,
        isBusy: Bool,
        unsavedFiles: [String] = []
    ) -> MergeArchiveSettlement {
        guard let merge = record.merge else { return .notWaiting }
        guard isEnabled, merge.ownBranch == workspaceBranch else { return .stopWaiting }
        guard pullRequests == .clear, !isBusy else { return .keepWaiting }
        guard unsavedFiles.isEmpty else { return .waitForUnsavedText(unsavedFiles) }
        return .archive(merge)
    }

    public static func isWorthRetrying(
        _ refusal: String, openPullRequests: [Int], unsavedFiles: [String] = [], hasArchiveScript: Bool = false
    ) -> Bool {
        if !unsavedFiles.isEmpty, !hasArchiveScript { return true }
        let standings = [OpenPullRequestStanding.open(openPullRequests), .lastSeenOpen(openPullRequests)]
        return refusal == MergeArchiveInFlight.unreadable
            || refusal.contains(OpenPullRequestStanding.uncheckedSentence)
            || (!openPullRequests.isEmpty && standings.contains { $0.refusal == refusal })
    }
}
