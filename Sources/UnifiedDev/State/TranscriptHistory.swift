import Foundation
import Observation
import Core

@MainActor
@Observable
final class HistoryWorkspaceGate {
    static let shared = HistoryWorkspaceGate()
    private var state = RewindHolds()
    @ObservationIgnored private var leases: [WorkspaceID: WorkspaceOperationLease] = [:]

    func holds(_ id: WorkspaceID) -> Bool { state.holds(id) }
    func blockingChat(for sessionID: SessionID, in id: WorkspaceID) -> SessionID? {
        state.blockingChat(for: sessionID, in: id)
    }
    func begin(_ id: WorkspaceID, worktree: String) -> Bool {
        guard !state.isWorking(in: id), let lease = WorkspaceOperationLease.acquire(in: worktree, operation: .rewind) else { return false }
        leases[id] = lease
        state.begin(id)
        return true
    }
    func lease(for id: WorkspaceID) -> WorkspaceOperationLease? { leases[id] }
    func end(_ id: WorkspaceID) -> [SessionID] {
        leases.removeValue(forKey: id)?.release()
        return state.end(id)
    }
    func wait(_ sessionID: SessionID, in id: WorkspaceID, stop: ChatStop) {
        state.wait(sessionID, in: id, stop: stop)
    }
    func block(_ id: WorkspaceID, by journal: CheckpointRewind) { state.block(id, by: journal) }
    func settle(_ id: WorkspaceID) { state.settle(id) }
}

@MainActor
@Observable
final class TranscriptHistory {
    var checkpoints: [TurnCheckpoint] = []
    var pendingRewind: CheckpointRewind?
    var failure: String?
    @ObservationIgnored var report: (String) -> Void = { _ in }
    private(set) var isCapturing = false
    var isFinalisingTurn = false
    private(set) var isRewinding = false
    var hasActiveTurn: Bool { active != nil }
    @ObservationIgnored private var active: TurnCheckpoint?
    @ObservationIgnored private var activeDeliveryID: DeliveryID?

    func load(store: Store, sessionID: SessionID, workspaceID: WorkspaceID?) async {
        do {
            checkpoints = try await store.turnCheckpoints(sessionID: sessionID)
            let journal = try await store.checkpointRewind(sessionID: sessionID)
            pendingRewind = journal?.stage == .complete ? nil : journal
        } catch { report("Could not load this conversation's turn history. \(error.readableMessage)") }
        guard let workspaceID else { return }
        let stored = try? await store.pendingCheckpointRewind(workspaceID: workspaceID)
        if let stored, stored.checkpoint.sessionID == sessionID { pendingRewind = stored }
        if let blocking = pendingRewind ?? stored { HistoryWorkspaceGate.shared.block(workspaceID, by: blocking) }
    }

    func cleanupRetired(store: Store, sessionID: SessionID, cwd: String) async {
        do { try await TurnCheckpointStore(store: store).cleanupRetired(sessionID: sessionID, cwd: cwd) } catch { failure = "Could not finish cleaning up old snapshots: \(error)" }
    }

    func begin(delivery: Delivery, store: Store, cwd: String) async {
        isCapturing = true
        defer { isCapturing = false }
        do {
            guard let saved = try await store.delivery(id: delivery.id), let seq = saved.deliveredSeq else {
                throw SnapshotFailure("The sent message has no stored sequence.")
            }
            active = try await TurnCheckpointStore(store: store).begin(
                sessionID: delivery.targetSessionID, cwd: cwd, startSeq: seq
            )
            activeDeliveryID = delivery.id
        } catch { report("This turn's file changes will not be listed. \(error.readableMessage)") }
    }

    func sent(delivery: Delivery, store: Store) async {
        do {
            guard let saved = try await store.delivery(id: delivery.id), let provider = saved.providerTurnID,
                  let seq = saved.deliveredSeq else { return }
            guard try await store.linkTurnCheckpoint(
                sessionID: saved.targetSessionID, startSeq: seq, providerTurnID: provider
            ) else { return }
            if var current = active, current.startSeq == seq {
                current.providerTurnID = provider
                active = current
            }
            merge(try await store.turnCheckpoints(sessionID: saved.targetSessionID))
        } catch { failure = "Could not link the turn to its snapshot: \(error)" }
    }

    func finish(store: Store, cwd: String, endSeq: Int, captureFiles: Bool = true) async {
        guard let checkpoint = active else { return }
        active = nil
        isCapturing = true
        defer { isCapturing = false; activeDeliveryID = nil }
        do {
            if !captureFiles {
                var closed = checkpoint
                closed.endSeq = max(endSeq, checkpoint.startSeq)
                try await store.saveTurnCheckpoint(closed)
                merge(try await store.turnCheckpoints(sessionID: checkpoint.sessionID))
                report("This turn's file changes will not be listed. Another turn had already started before it finished.")
                return
            }
            var providerTurnID = checkpoint.providerTurnID
            if let id = activeDeliveryID, let delivery = try await store.delivery(id: id) {
                providerTurnID = delivery.providerTurnID ?? providerTurnID
            }
            _ = try await TurnCheckpointStore(store: store).finish(
                id: checkpoint.id, sessionID: checkpoint.sessionID, cwd: cwd, endSeq: max(endSeq, checkpoint.startSeq),
                providerTurnID: providerTurnID
            )
            merge(try await store.turnCheckpoints(sessionID: checkpoint.sessionID))
        } catch { report("This turn's file changes will not be listed. \(error.readableMessage)") }
    }

    private func merge(_ records: [TurnCheckpoint]) {
        let previous = Dictionary(checkpoints.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        checkpoints = records.map { record in
            var merged = record
            if merged.after == nil, let completed = previous[record.id], completed.after != nil {
                merged.after = completed.after
                merged.endSeq = completed.endSeq
            }
            merged.providerTurnID = merged.providerTurnID ?? previous[record.id]?.providerTurnID
            return merged
        }
    }

    func diff(_ checkpoint: TurnCheckpoint, store: Store, cwd: String, path: String? = nil) async throws -> String {
        try await TurnCheckpointStore(store: store).diff(checkpoint, cwd: cwd, path: path)
    }

    func files(_ checkpoint: TurnCheckpoint, cwd: String) async throws -> [ChangedFile] {
        guard let after = checkpoint.after else { throw SnapshotFailure("This turn has no completed snapshot.") }
        return try await Git.snapshotFiles(from: checkpoint.before, to: after, in: cwd)
    }

    func rewind(_ checkpoint: TurnCheckpoint, restoringFiles: Bool, transcript: TranscriptModel, app: AppModel) async {
        guard let workspace = transcript.workspace, let store = app.store,
              let turnID = checkpoint.providerTurnID, transcript.session.agentKind == .codex,
              !isRewinding, !HistoryWorkspaceGate.shared.holds(workspace.id),
              HistoryWorkspaceGate.shared.begin(workspace.id, worktree: transcript.cwd) else { return }
        isRewinding = true
        defer { endRewind(in: workspace.id, app: app) }
        let service = TurnCheckpointStore(store: store)
        do {
            try await requireIdleWorkspace(transcript: transcript, app: app, store: store)
            guard try await store.pendingCheckpointRewind(workspaceID: workspace.id) == nil else {
                throw SnapshotFailure("Resolve the previous interrupted rewind first.")
            }
            let backup = try await store.prepareTranscriptRewind(checkpoint)
            try requireAttachments(backup.prompt, cwd: transcript.cwd)
            guard case .retained(let providerThreadID) = try await transcript.providerTurnPresence(turnID) else {
                throw ConversationRewindError.missingTurn
            }
            try await requireIdleWorkspace(transcript: transcript, app: app, store: store)
            var journal = try await service.prepareRewind(
                checkpoint: checkpoint, cwd: transcript.cwd, restoringFiles: restoringFiles,
                providerThreadID: providerThreadID, operationLease: HistoryWorkspaceGate.shared.lease(for: workspace.id)
            )
            pendingRewind = journal
            HistoryWorkspaceGate.shared.block(workspace.id, by: journal)
            if restoringFiles {
                try await Git.restoreSnapshot(checkpoint.before, in: transcript.cwd)
                journal.stage = .filesRestored
                try await service.markRewind(journal)
                pendingRewind = journal
            }
            try await transcript.rewindProvider(beforeTurnID: turnID)
            journal.stage = .providerReverted
            try await service.markRewind(journal)
            pendingRewind = journal
            try await finishRewind(journal, transcript: transcript, app: app, store: store)
        } catch {
            await rewindFailed("Rewind could not finish: \(error.readableMessage)", transcript: transcript, service: service)
        }
    }

    func recover(transcript: TranscriptModel, app: AppModel) async {
        guard pendingRewind != nil, let workspace = transcript.workspace, let store = app.store, !isRewinding,
              HistoryWorkspaceGate.shared.begin(workspace.id, worktree: transcript.cwd) else { return }
        isRewinding = true
        defer { endRewind(in: workspace.id, app: app) }
        let service = TurnCheckpointStore(store: store)
        do {
            guard let journal = try await service.pendingRewind(sessionID: transcript.session.id) else {
                await settleRewind(transcript: transcript)
                return
            }
            guard let turnID = journal.checkpoint.providerTurnID else { throw ConversationRewindError.missingTurn }
            try await requireIdleWorkspace(
                transcript: transcript, app: app, store: store, allowsQueue: RewindHolds.allowsRecovery
            )
            let decision: CheckpointRewind.RecoveryDecision = journal.stage == .providerReverted
                ? .completeRewind
                : journal.recoveryDecision(given: try await transcript.providerTurnPresence(turnID))
            if decision == .completeRewind {
                var confirmed = journal
                confirmed.stage = .providerReverted
                try await store.saveCheckpointRewind(confirmed)
                try await finishRewind(confirmed, transcript: transcript, app: app, store: store)
            } else {
                if let recovery = journal.recovery { try await Git.restoreSnapshot(recovery, in: transcript.cwd) }
                var resolved = journal
                resolved.stage = .complete
                resolved.failure = nil
                try await store.saveCheckpointRewind(resolved)
                pendingRewind = nil
                failure = decision == .undoUnproven ? CheckpointRewind.unprovenRecoveryNotice : nil
                HistoryWorkspaceGate.shared.settle(workspace.id)
            }
        } catch {
            await rewindFailed("Could not resolve the interrupted rewind: \(error)", transcript: transcript, service: service)
        }
    }

    private func rewindFailed(_ message: String, transcript: TranscriptModel, service: TurnCheckpointStore) async {
        if let journal = pendingRewind {
            pendingRewind = await service.recordFailure(message, of: journal)
            if pendingRewind == nil { return await settleRewind(transcript: transcript) }
        }
        failure = message
    }

    private func endRewind(in workspaceID: WorkspaceID, app: AppModel) {
        isRewinding = false
        let waiting = HistoryWorkspaceGate.shared.end(workspaceID)
        guard let model = app.existingModel(for: workspaceID) else { return }
        for sessionID in waiting {
            guard let chat = model.existingTranscript(for: sessionID) else { continue }
            Task { await chat.drain() }
        }
        Task { await model.wakeQueuedCanvasComments() }
    }

    private func finishRewind(_ journal: CheckpointRewind, transcript: TranscriptModel, app: AppModel, store: Store) async throws {
        _ = try await store.completeTranscriptRewind(sessionID: transcript.session.id)
        try await TurnCheckpointStore(store: store).removeAfter(
            sessionID: transcript.session.id, seq: journal.checkpoint.startSeq, cwd: transcript.cwd
        )
        await settleRewind(transcript: transcript)
    }

    private func settleRewind(transcript: TranscriptModel) async {
        await transcript.reloadAfterRewind()
        pendingRewind = nil
        failure = nil
        if let workspace = transcript.workspace {
            HistoryWorkspaceGate.shared.settle(workspace.id)
        }
    }

    private func requireIdleWorkspace(
        transcript: TranscriptModel, app: AppModel, store: Store,
        allowsQueue: ([Delivery]) -> Bool = { Delivery.messages(in: $0).isEmpty }
    ) async throws {
        guard let workspace = transcript.workspace, !app.isArchiving(workspace.id) else { throw ConversationRewindError.busy }
        let sessions = try await store.sessions(workspaceID: workspace.id)
        let model = app.existingModel(for: workspace.id)
        guard model?.isRunningSetup != true else { throw ConversationRewindError.busy }
        for session in sessions {
            let live = model?.existingTranscript(for: session.id)
            guard !session.state.isMidTurn, live?.isRunning != true, live?.isAwaitingPermission != true, live?.sending == nil,
                  live?.backgroundWork == nil, live?.subagents.isWorking != true,
                  live?.history.isCapturing != true, live?.history.isFinalisingTurn != true, live?.history.hasActiveTurn != true,
                  allowsQueue(try await store.pendingDeliveries(sessionID: session.id)) else {
                throw ConversationRewindError.busy
            }
        }
    }

    private func requireAttachments(_ prompt: String, cwd: String) throws {
        for path in AttachmentDraft.parse(prompt).paths {
            guard FileManager.default.fileExists(atPath: PromptAttachment.sent(path: path).url(in: cwd).path) else {
                throw SnapshotFailure("An attachment from this message is missing: \(path)")
            }
        }
    }
}
