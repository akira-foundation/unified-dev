import Core

extension AppModel {
    func addRepository(at path: String, presentedIn surface: ProjectSetupSurface = .main) async {
        guard manager != nil else { return }

        let facts = await RepositoryStarter.inspect(path)
        switch FolderVerdict.of(facts) {
        case .alreadyRepository(let root):
            await addKnownRepository(at: root)

        case .refuse(let refusal):
            alert = AppAlert(title: "Unified Dev will not add this folder", message: refusal.sentence)

        case .offer:
            await offerToStartRepository(at: facts.path, presentedIn: surface)
        }
    }

    @discardableResult
    private func addKnownRepository(at path: String) async -> Repo? {
        guard let manager else { return nil }
        do {
            let repo = try await manager.addRepository(at: path, profileID: activeProfileID)
            try await manager.trust(repo)
            if let sentence = ProfileNotice.alreadyElsewhere(repo, active: activeProfileID, profiles: profiles) {
                notice = Notice(message: sentence)
            }
            return repo
        } catch {
            alert = AppAlert(title: "Could not add that folder", message: error.readableMessage)
            return nil
        }
    }

    func addStartedProject(at path: String) async -> Repo? {
        await addKnownRepository(at: path)
    }

    private func offerToStartRepository(at path: String, presentedIn surface: ProjectSetupSurface) async {
        let contents = await Task.detached { RepositoryStarter.scan(path) }.value
        let identityProblem = await RepositoryStarter.identityProblem(at: path)

        ProjectSetup.shared.present(ProjectSetup.Request(
            path: path,
            contents: contents,
            surface: surface,
            identityProblem: identityProblem
        ))
    }

    func finishProjectSetup(_ path: String?) async {
        ProjectSetup.shared.dismiss()
        guard let path else { return }
        await addKnownRepository(at: path)
    }

    func projectRemoval(_ repo: Repo) -> Confirmation {
        let mine = workspaces.filter { $0.repoID == repo.id }
        let losses = canvasArchiveQuestion(of: modelledWorkspaceIDs(of: repo))?.losses ?? []
        acknowledgedCanvasLosses[repo.id] = losses
        return ProjectRemoval.confirmation(
            for: repo,
            workspaces: mine,
            runningAgents: mine.count { isRunning($0) },
            canvasLosses: losses
        )
    }

    private func modelledWorkspaceIDs(of repo: Repo) -> [WorkspaceID] {
        workspaceModels.filter { $0.value.workspace.repoID == repo.id }.map(\.key)
    }

    func removeRepository(_ repo: Repo) async {
        guard let store else { return }
        do {
            try await store.requireRepoCanBeRemoved(id: repo.id)
        } catch {
            alert = AppAlert(title: "Could not remove the project", message: error.readableMessage)
            return
        }

        let doomed = workspaceModels.filter { $0.value.workspace.repoID == repo.id }
        await flushCanvasDocuments(of: doomed.keys)
        let question = canvasArchiveQuestion(of: doomed.keys)
        let acknowledged = acknowledgedCanvasLosses.removeValue(forKey: repo.id) ?? []
        if let question, CanvasArchiveQuestion.asks(question.losses, acknowledged: acknowledged) {
            alert = AppAlert(title: "\(repo.name) was not removed", message: question.refusal)
            return
        }
        for (_, model) in doomed { model.stopEverything() }
        var sessions = doomed.mapValues { $0.sessions.map(\.id) }
        for (id, model) in doomed {
            await model.shutdown()
            model.teardown()
            workspaceModels[id] = nil
        }
        let removed = ((try? await store.workspaces(repoID: repo.id, includeArchived: true)) ?? []).map(\.id)
        let stored = await WorkspaceDefaults.sessions(of: removed, in: store)
        sessions.merge(stored) { $0 + $1 }

        do {
            try await store.deleteRepo(id: repo.id)
            await forgetDefaults(ofGone: removed, sessions: sessions, in: store)
            forgetDraft(ofRemoved: repo.id)
        } catch {
            alert = AppAlert(
                title: "Could not remove the project",
                message: TranscriptStanding.complaint(about: error)
            )
        }
    }

    func toggleCollapsed(_ repo: Repo) async {
        guard let store else { return }
        _ = try? await store.update(repoID: repo.id) { $0.collapsed.toggle() }
    }

    func toggleHidden(_ repo: Repo) async {
        guard let store else { return }
        _ = try? await store.update(repoID: repo.id) { $0.hidden.toggle() }
    }

    func bringBack(_ repoID: RepoID) async {
        await manager?.bringProjectBack(repoID, because: "a draft was put in it")
    }

    func rename(_ repo: Repo, to name: String) async {
        guard let store, !name.isEmpty else { return }
        _ = try? await store.update(repoID: repo.id) { $0.name = name }
    }
}
