import SwiftUI
import Core

struct TurnHistoryNotice: View {
    var transcript: TranscriptModel
    @Environment(AppModel.self) private var app
    @State private var confirmsRecovery = false

    private static let rewindTitle = "A rewind needs recovery before this workspace can continue."

    private var blockingChat: SessionID? {
        transcript.workspace.flatMap {
            HistoryWorkspaceGate.shared.blockingChat(for: transcript.session.id, in: $0.id)
        }
    }

    var body: some View {
        if transcript.history.pendingRewind != nil {
            NoticePiece(tone: .warning, announcement: NoticeTone.warning.spoken(Self.rewindTitle)) {
                VStack(alignment: .leading, spacing: Metrics.spacingSmall) {
                    Text(Self.rewindTitle)
                        .font(Typo.labelEmphasis)
                        .foregroundStyle(Palette.textPrimary)
                        .layoutPriority(1)
                    if let failure = transcript.history.failure {
                        Text(failure)
                            .font(Typo.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .layoutPriority(1)
                            .textSelection(.enabled)
                    }
                }
            } actions: {
                Button("Resolve Rewind") { confirmsRecovery = true }
                    .buttonStyle(.glass)
                    .disabled(transcript.history.isRewinding)
            }
            .noticeMaterial(.warning)
            .alert("Resolve the interrupted rewind?", isPresented: $confirmsRecovery) {
                Button("Cancel", role: .cancel) {}
                Button("Resolve Rewind") {
                    Task { await transcript.history.recover(transcript: transcript, app: app) }
                }
            } message: {
                Text("Unified Dev checks the agent's history, completes the rewind if it can confirm the agent went back, and otherwise restores the saved files and staging. Later file edits may be replaced. Stop terminal commands first.")
            }
        } else {
            refusalNotice
        }
    }

    @ViewBuilder
    private var refusalNotice: some View {
        if let blockingChat {
            errorNotice(RewindHolds.blockedSentence) {
                if let workspace = transcript.workspace, let model = app.existingModel(for: workspace.id) {
                    Button("Open Recovery Chat") {
                        WorkspaceTabsStore.shared.reveal(.chat(blockingChat), in: model)
                    }
                    .buttonStyle(.glass)
                }
            }
        } else {
            failureNotice
        }
    }

    @ViewBuilder
    private var failureNotice: some View {
        if let failure = transcript.history.failure {
            errorNotice(failure, onDismiss: { transcript.history.failure = nil }, actions: { EmptyView() })
        }
    }

    private func errorNotice(
        _ message: String, onDismiss: (() -> Void)? = nil, @ViewBuilder actions: () -> some View
    ) -> some View {
        NoticePiece(tone: .error, announcement: NoticeTone.error.spoken(message), onDismiss: onDismiss) {
            Text(message)
                .font(Typo.label)
                .foregroundStyle(Palette.textPrimary)
                .layoutPriority(1)
                .textSelection(.enabled)
        } actions: {
            actions()
        }
        .noticeMaterial(.error)
    }
}

private extension View {
    func noticeMaterial(_ tone: NoticeTone) -> some View {
        noticeGlass(tone)
            .padding(.bottom, Metrics.spacingSmall)
    }
}
