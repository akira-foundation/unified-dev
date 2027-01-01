import Core

extension AppModel {
    func noteCurrentPullRequest(_ pullRequest: PullRequest, for id: WorkspaceID) async {
        guard let store,
              let workspace = workspaces.first(where: { $0.id == id }),
              let repo = repo(for: workspace),
              !isArchiving(id) else { return }
        noteForOpenPullRequests(pullRequest, of: workspace)

        let isCommandRunning = pullRequest.isMerged ? await isRunningCommand(in: id) : false
        let decision = try? await MergeArchiveRead.note(
            pullRequest,
            workspaceID: id,
            workspaceBranch: workspace.branch,
            isEnabled: SettingsLoader.load(repo: repo.path).archiveOnMerge,
            isAgentMidTurn: isAgentMidTurn(workspace),
            isCommandRunning: isCommandRunning,
            store: store
        )
        let isNewCommandWait = decision.map {
            mergeArchiveWaits.record(
                $0, for: id, pullRequest: pullRequest.number, mergedHead: pullRequest.headCommit,
                ownBranch: workspace.branch
            )
        } ?? false
        switch decision {
        case .archiveNow:
            await archiveOnMerge(workspace, merge: WorkspacePullRequestRecord.Merge(
                number: pullRequest.number, head: pullRequest.headCommit, ownBranch: workspace.branch
            ))
        case .archiveAfterTurn:
            Log.archive.info(
                "\(workspace.name, privacy: .public) merged mid turn and will be archived when the turn ends"
            )
        case .waitForCommand:
            watchMergeWaits()
            guard isNewCommandWait else { return }
            notice = Notice(
                message: "\(workspace.name) merged. It will be archived once the command still "
                    + "running in it ends.",
                tone: .information
            )
        case .leave, .forget, nil:
            break
        }
    }

    func archiveIfMergeWaiting(_ workspace: Workspace, wasStopped: Bool) async {
        let isCommandRunning = wasStopped ? false : await isRunningCommand(in: workspace.id)
        let mergedHead = mergeArchiveWaits.mergedHeads[workspace.id]
        let settlement = mergeArchiveWaits.settle(
            workspace.id,
            isAgentMidTurn: isAgentMidTurn(workspace),
            isCommandRunning: isCommandRunning,
            wasStopped: wasStopped,
            ownBranch: workspace.branch
        )
        switch settlement {
        case .notWaiting:
            guard wasStopped,
                  pullRequestRecords[workspace.id]?.hasNothingLeftOpen == true else { return }
            await stopWaitingToArchive(workspace)
            noticeStoppedAfterMerging(workspace)
        case .keepWaiting:
            watchMergeWaits()
        case .dropMoved:
            await stopWaitingToArchive(workspace)
            try? await store?.recordPullRequestSeenOpen(nil, workspaceID: workspace.id)
        case .dropStopped:
            await stopWaitingToArchive(workspace)
            try? await store?.recordPullRequestSeenOpen(nil, workspaceID: workspace.id)
            noticeStoppedAfterMerging(workspace)
        case .archive(let number):
            guard let store,
                  let repo = repo(for: workspace),
                  SettingsLoader.load(repo: repo.path).archiveOnMerge,
                  (try? await store.takePullRequestSeenOpen(number, workspaceID: workspace.id)) == true
            else { return }
            await archiveOnMerge(workspace, merge: WorkspacePullRequestRecord.Merge(
                number: number, head: mergedHead, ownBranch: workspace.branch
            ))
        }
    }

    private func noticeStoppedAfterMerging(_ workspace: Workspace) {
        notice = Notice(
            message: "\(workspace.name) merged while work was still running in it. You stopped a "
                + "turn there, so it was not archived.",
            tone: .warning
        )
    }

    private func isRunningCommand(in id: WorkspaceID) async -> Bool {
        if existingModel(for: id)?.hasRunningBackgroundTasks == true { return true }
        return await TerminalSessionStore.shared.isRunningCommand(in: id)
    }

    func settleMergeWaitsAfterTerminalActivity() {
        let running = TerminalSessionStore.shared.runningWorkspaceIDs
        let ended = terminalRunningWorkspaceIDs.subtracting(running)
        terminalRunningWorkspaceIDs = running
        for id in ended.intersection(mergeArchiveWaits.ids) {
            guard let workspace = workspaces.first(where: { $0.id == id }) else { continue }
            Task { await archiveIfMergeWaiting(workspace, wasStopped: false) }
        }
    }

    private func watchMergeWaits() {
        guard mergeArchiveWatch == nil, !mergeArchiveWaits.recheckedIDs.isEmpty else { return }
        mergeArchiveWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: MergeArchiveWaits.recheckInterval)
                guard let self else { return }
                await self.settleMergeWaits()
                if self.mergeArchiveWaits.recheckedIDs.isEmpty {
                    self.mergeArchiveWatch = nil
                    return
                }
            }
        }
    }

    private func settleMergeWaits() async {
        for id in mergeArchiveWaits.recheckedIDs where !isArchiving(id) {
            guard let workspace = workspaces.first(where: { $0.id == id }) else {
                mergeArchiveWaits.forget(id)
                continue
            }
            await archiveIfMergeWaiting(workspace, wasStopped: false)
        }
    }

    func archiveOnMerge(_ workspace: Workspace, merge: WorkspacePullRequestRecord.Merge) async {
        guard let store, !isArchiving(workspace.id) else { return }
        do {
            try await store.startWaitingToArchive(merge, workspaceID: workspace.id)
        } catch {
            refuseArchiveOnMerge(workspace, because: error.readableMessage)
            return
        }
        await readPullRequestRecord(of: workspace.id)
        await archiveOnceSettled(workspace, announces: true)
    }

    func archiveOnceSettled(_ workspace: Workspace, announces: Bool) async {
        guard let store, let manager, let repo = repo(for: workspace), !isArchiving(workspace.id),
              pullRequestRecords[workspace.id] != nil,
              settlingMergeIDs.insert(workspace.id).inserted else { return }
        defer { settlingMergeIDs.remove(workspace.id) }

        let pullRequests = await checkOpenPullRequests(of: workspace)
        let isCommandRunning = await isRunningCommand(in: workspace.id)
        let unsavedFiles = await manager.unsavedFiles(in: workspace)
        mergeArchiveWaits.noteUnsavedText(unsavedFiles, in: workspace.id)
        guard let record = pullRequestRecords[workspace.id] else { return }
        switch MergeArchiveSettlement.decide(
            record,
            workspaceBranch: workspaces.first { $0.id == workspace.id }?.branch ?? workspace.branch,
            isEnabled: SettingsLoader.load(repo: repo.path).archiveOnMerge,
            pullRequests: pullRequests,
            isBusy: isAgentMidTurn(workspace) || isCommandRunning,
            unsavedFiles: unsavedFiles
        ) {
        case .notWaiting:
            return
        case .stopWaiting:
            await stopWaitingToArchive(workspace)
        case .keepWaiting:
            guard announces, let message = pullRequests.noticeAfterMerging(workspace.name) else { return }
            notice = Notice(message: message, tone: .information)
        case .waitForUnsavedText(let files):
            noticeUnsavedText(files, holding: workspace)
        case .archive(let merge):
            await archiveMerged(workspace, mergedHead: merge.head, announces: announces, store: store)
        }
    }

    private func archiveMerged(_ workspace: Workspace, mergedHead: String?, announces: Bool, store: Store) async {
        if let objection = await WorkspaceArchiveSafety.objection(to: workspace, excusing: nil, store: store) {
            await giveUpArchiveOnMerge(workspace, because: objection)
            return
        }
        let inFlight = await MergeArchiveInFlightRead.objection(worktree: workspace.path, mergedHead: mergedHead)
        guard !isArchiving(workspace.id),
              pullRequestRecords[workspace.id]?.isWaitingToArchive == true else { return }
        if let inFlight {
            Log.archive.info(
                "\(workspace.name, privacy: .public) merged and was held back: \(inFlight, privacy: .private)"
            )
            await holdArchiveOnMerge(workspace, because: inFlight, announces: announces)
            return
        }
        Log.archive.info("\(workspace.name, privacy: .public) merged and is being archived")
        guard case .refused(let reason) = await archive(
            workspace, deleteBranch: nil, allowsConfirmation: false
        ) else { return }
        await holdArchiveOnMerge(workspace, because: reason, announces: announces)
    }

    private func holdArchiveOnMerge(
        _ workspace: Workspace, because reason: String, announces: Bool
    ) async {
        let unsavedFiles = await manager?.unsavedFiles(in: workspace) ?? []
        let settings = repo(for: workspace).map { SettingsLoader.load(repo: $0.path) }
        guard MergeArchiveSettlement.isWorthRetrying(
            reason, openPullRequests: archiveBlockers(of: workspace.id), unsavedFiles: unsavedFiles,
            hasArchiveScript: settings?.archiveScript != nil || settings?.scriptFiles[.archive] != nil
        ) else {
            await giveUpArchiveOnMerge(workspace, because: reason)
            return
        }
        guard unsavedFiles.isEmpty else {
            noticeUnsavedText(unsavedFiles, holding: workspace)
            return
        }
        if announces { refuseArchiveOnMerge(workspace, because: reason) }
    }

    private func noticeUnsavedText(_ files: [String], holding workspace: Workspace) {
        guard mergeArchiveWaits.announceUnsavedText(in: workspace.id) else { return }
        notice = Notice(
            message: UnsavedText.noticeAfterMerging(workspace.name, files: files), tone: .information,
            dismissal: .untilDismissed
        )
    }

    private func giveUpArchiveOnMerge(_ workspace: Workspace, because reason: String) async {
        await stopWaitingToArchive(workspace)
        refuseArchiveOnMerge(workspace, because: reason)
    }

    private func stopWaitingToArchive(_ workspace: Workspace) async {
        mergeArchiveWaits.noteUnsavedText([], in: workspace.id)
        try? await store?.stopWaitingToArchive(workspaceID: workspace.id)
        await readPullRequestRecord(of: workspace.id)
    }

    private func refuseArchiveOnMerge(_ workspace: Workspace, because reason: String) {
        notice = Notice(
            message: "\(workspace.name) merged and was not archived. \(reason)",
            tone: .warning
        )
    }
}
