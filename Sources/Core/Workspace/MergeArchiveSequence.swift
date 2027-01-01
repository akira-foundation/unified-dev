public struct MergeArchiveLook: Sendable {
    public var record: WorkspacePullRequestRecord
    public var workspaceBranch: String
    public var isEnabled: Bool
    public var pullRequests: OpenPullRequestStanding
    public var isBusy: Bool
    public var unsavedFiles: [String]

    public init(
        record: WorkspacePullRequestRecord, workspaceBranch: String, isEnabled: Bool,
        pullRequests: OpenPullRequestStanding, isBusy: Bool, unsavedFiles: [String]
    ) {
        self.record = record
        self.workspaceBranch = workspaceBranch
        self.isEnabled = isEnabled
        self.pullRequests = pullRequests
        self.isBusy = isBusy
        self.unsavedFiles = unsavedFiles
    }
}

public enum MergeArchiveNews: Sendable, Equatable {
    case held(OpenPullRequestStanding)
    case unsavedText([String])
    case notArchived(String)
}

@MainActor
public protocol MergeArchiveSteps {
    var isStillWaiting: Bool { get }
    var openPullRequests: [Int] { get }
    var hasArchiveScript: Bool { get }

    func look() async -> MergeArchiveLook?
    func unsavedFiles() async -> [String]
    func objection() async -> String?
    func inFlight(mergedHead: String?) async -> String?
    func archive() async -> WorkspaceArchiveOutcome
    func stopWaiting() async
    func tell(_ news: MergeArchiveNews)
}

public enum MergeArchiveSequence {
    @MainActor
    public static func run(_ steps: some MergeArchiveSteps, announces: Bool) async {
        guard let look = await steps.look() else { return }
        switch MergeArchiveSettlement.decide(
            look.record, workspaceBranch: look.workspaceBranch, isEnabled: look.isEnabled,
            pullRequests: look.pullRequests, isBusy: look.isBusy, unsavedFiles: look.unsavedFiles
        ) {
        case .notWaiting:
            return
        case .stopWaiting:
            await steps.stopWaiting()
        case .keepWaiting:
            if announces { steps.tell(.held(look.pullRequests)) }
        case .waitForUnsavedText(let files):
            steps.tell(.unsavedText(files))
        case .archive(let merge):
            await goAhead(steps, mergedHead: merge.head, announces: announces)
        }
    }

    @MainActor
    private static func goAhead(_ steps: some MergeArchiveSteps, mergedHead: String?, announces: Bool) async {
        if let objection = await steps.objection() {
            await giveUp(steps, because: objection)
            return
        }
        let inFlight = await steps.inFlight(mergedHead: mergedHead)
        guard steps.isStillWaiting else { return }
        if let inFlight {
            await hold(steps, because: inFlight, announces: announces)
            return
        }
        guard case .refused(let reason) = await steps.archive() else { return }
        await hold(steps, because: reason, announces: announces)
    }

    @MainActor
    private static func hold(_ steps: some MergeArchiveSteps, because reason: String, announces: Bool) async {
        let unsavedFiles = await steps.unsavedFiles()
        guard MergeArchiveSettlement.isWorthRetrying(
            reason, openPullRequests: steps.openPullRequests, unsavedFiles: unsavedFiles,
            hasArchiveScript: steps.hasArchiveScript
        ) else {
            await giveUp(steps, because: reason)
            return
        }
        guard unsavedFiles.isEmpty else {
            steps.tell(.unsavedText(unsavedFiles))
            return
        }
        if announces { steps.tell(.notArchived(reason)) }
    }

    @MainActor
    private static func giveUp(_ steps: some MergeArchiveSteps, because reason: String) async {
        await steps.stopWaiting()
        steps.tell(.notArchived(reason))
    }
}
