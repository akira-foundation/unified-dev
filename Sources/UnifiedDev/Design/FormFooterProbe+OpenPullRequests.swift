import Core
import SwiftUI

#if DEBUG
extension FormFooterProbe {
    struct OpenPullRequestsScreen: View {
        static let size = CGSize(width: 760, height: 1_020)

        @State private var app = Self.model()
        @State private var renaming: WorkspaceID?

        private static let repoID = RepoID("app")
        private static let waiting = workspace("Harbour", changed: true)
        private static let several = workspace("Lisbon")
        private static let single = workspace("Valencia")
        private static let settled = workspace("Madeira")

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                group("Sidebar: merged and waiting, two open, only its own open, none open") {
                    VStack(spacing: 0) {
                        ForEach([Self.waiting, Self.several, Self.single, Self.settled]) { row($0) }
                    }
                    .frame(width: 260)
                }
                group("The card over the waiting row") {
                    WorkspaceHoverCardView(card: WorkspaceHoverCard.make(
                        workspace: Self.waiting, pullRequest: Self.pullRequest(11, "MERGED"),
                        openPullRequests: app.openPullRequestMark(of: Self.waiting.id, current: nil)
                    ))
                }
                group("The pull request bar, held and free") {
                    bar(open: [12, 14])
                    bar(open: [])
                }
                group("After the merge, and when Archive is pressed on a stale window") {
                    if let message = OpenPullRequestStanding.open([12, 14]).noticeAfterMerging("Harbour") {
                        NoticeBanner(notice: Notice(message: message), onDismiss: {})
                    }
                    if let refusal = OpenPullRequestStanding.open([12, 14]).refusal {
                        NoticeBanner(
                            notice: Notice(message: "Harbour was not archived. \(refusal)", tone: .warning), onDismiss: {}
                        )
                    }
                }
                group("Search panel") {
                    SearchPanelCommandRow(
                        hit: SearchPanelCommandHit(item: MenuBarCatalogue[.archive]), isEnabled: false,
                        blockedReason: OpenPullRequestStanding.stillOpen([12, 14]), isSelected: false,
                        onPick: {}, onHover: {}
                    )
                }
                group("By hand, when the pull requests could not be read") {
                    ArchiveConfirmationPopover(
                        request: ArchiveRequest(
                            workspace: Self.settled, report: WorkspaceSafetyReport(),
                            hazards: ArchiveHazards(arePullRequestsUnchecked: true)
                        ),
                        onConfirm: {}, onCancel: {}
                    )
                }
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(app)
        }

        private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Typo.label).foregroundStyle(Palette.textSecondary)
                content()
            }
        }

        private func row(_ workspace: Workspace) -> some View {
            WorkspaceRow(
                workspace: workspace, isRunning: false, renaming: $renaming, onArchive: { _ in },
                archiveRequest: .constant(nil), menuArchiveRequest: .constant(nil)
            )
            .frame(height: 32)
        }

        private func bar(open: [Int]) -> some View {
            PullRequestBarContent(
                standing: PullRequestStanding.of(
                    branch: "fix/11-harbour", baseBranch: "develop", pullRequest: Self.pullRequest(11, "MERGED"),
                    openPullRequests: open
                ),
                branchActions: .allowed, isWorking: false, mergeMethod: .squash, canMerge: false,
                worktree: "/tmp/unifieddev-probe", onChooseMergeMethod: { _ in }, onAct: { _ in }, onReach: { _ in }
            )
            .frame(width: Metrics.inspectorWidth)
        }

        private static func model() -> AppModel {
            let app = AppModel()
            var merged = record([12, 14])
            merged.startWaiting(for: WorkspacePullRequestRecord.Merge(number: 11, head: nil, ownBranch: "fix/11-harbour"))
            app.pullRequestRecords = [
                waiting.id: merged, several.id: record([21, 22]), single.id: record([31]),
            ]
            let tracker = WorkspacePullRequests.shared
            tracker.set(pullRequest(11, "MERGED"), for: waiting.id)
            tracker.set(pullRequest(21, "OPEN"), for: several.id)
            tracker.set(pullRequest(31, "OPEN"), for: single.id)
            tracker.set(pullRequest(41, "MERGED"), for: settled.id)
            return app
        }

        private static func record(_ open: [Int]) -> WorkspacePullRequestRecord {
            var record = WorkspacePullRequestRecord()
            record.adopt(open.map { OpenPullRequest(number: $0, branch: "fix/\($0)") }, ownBranch: "")
            return record
        }

        private static func pullRequest(_ number: Int, _ state: String) -> PullRequest {
            PullRequest(
                number: number, title: "Keep the harbour lights on", url: "https://github.com/akira/app/pull/\(number)",
                state: state, branch: "fix/\(number)", closedAt: nil
            )
        }

        private static func workspace(_ name: String, changed: Bool = false) -> Workspace {
            Workspace(
                repoID: repoID, name: name, branch: "fix/11-\(name.lowercased())", path: "/tmp/\(name)",
                baseBranch: "develop", additions: changed ? 41 : 0, deletions: changed ? 12 : 0,
                changedFiles: changed ? 4 : 0
            )
        }
    }
}
#endif
