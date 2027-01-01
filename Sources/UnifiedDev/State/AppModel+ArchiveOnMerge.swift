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

        await MergeArchiveSequence.run(
            MergedWorkspace(app: self, workspace: workspace, repo: repo, manager: manager, store: store),
            announces: announces
        )
    }

    private struct MergedWorkspace: MergeArchiveSteps {
        let app: AppModel
        let workspace: Workspace
        let repo: Repo
        let manager: WorkspaceManager
        let store: Store

        var openPullRequests: [Int] { app.archiveBlockers(of: workspace.id) }

        var isStillWaiting: Bool {
            !app.isArchiving(workspace.id) && app.pullRequestRecords[workspace.id]?.isWaitingToArchive == true
        }

        var hasArchiveScript: Bool {
            let settings = SettingsLoader.load(repo: repo.path)
            return settings.archiveScript != nil || settings.scriptFiles[.archive] != nil
        }

        func look() async -> MergeArchiveLook? {
            let pullRequests = await app.checkOpenPullRequests(of: workspace)
            let isCommandRunning = await app.isRunningCommand(in: workspace.id)
            let unsavedFiles = await self.unsavedFiles()
            app.mergeArchiveWaits.noteUnsavedText(unsavedFiles, in: workspace.id)
            guard let record = app.pullRequestRecords[workspace.id] else { return nil }
            return MergeArchiveLook(
                record: record,
                workspaceBranch: app.workspaces.first { $0.id == workspace.id }?.branch ?? workspace.branch,
                isEnabled: SettingsLoader.load(repo: repo.path).archiveOnMerge,
                pullRequests: pullRequests,
                isBusy: app.isAgentMidTurn(workspace) || isCommandRunning,
                unsavedFiles: unsavedFiles
            )
        }

        func unsavedFiles() async -> [String] { await manager.unsavedFiles(in: workspace) }

        func objection() async -> String? {
            await WorkspaceArchiveSafety.objection(to: workspace, excusing: nil, store: store)
        }

        func inFlight(mergedHead: String?) async -> String? {
            let inFlight = await MergeArchiveInFlightRead.objection(worktree: workspace.path, mergedHead: mergedHead)
            if let inFlight {
                Log.archive.info(
                    "\(workspace.name, privacy: .public) merged and was held back: \(inFlight, privacy: .private)"
                )
            }
            return inFlight
        }

        func archive() async -> WorkspaceArchiveOutcome {
            Log.archive.info("\(workspace.name, privacy: .public) merged and is being archived")
            return await app.archive(workspace, deleteBranch: nil, allowsConfirmation: false)
        }

        func stopWaiting() async { await app.stopWaitingToArchive(workspace) }

        func tell(_ news: MergeArchiveNews) {
            switch news {
            case .held(let pullRequests):
                guard let message = pullRequests.noticeAfterMerging(workspace.name) else { return }
                app.notice = Notice(message: message, tone: .information)
            case .unsavedText(let files):
                guard app.mergeArchiveWaits.announceUnsavedText(in: workspace.id) else { return }
                app.notice = Notice(
                    message: UnsavedText.noticeAfterMerging(workspace.name, files: files), tone: .information,
                    dismissal: .untilDismissed
                )
            case .notArchived(let reason):
                app.refuseArchiveOnMerge(workspace, because: reason)
            }
        }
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
