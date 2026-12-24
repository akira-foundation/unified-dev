import Foundation

extension WorkSuggestionLaunch {
    public static func admit(
        _ path: String, filedAs id: WorkSuggestionID, active: ProfileID, into chosen: ProfileID? = nil,
        approving approval: RepositorySetupApproval? = nil, with manager: WorkspaceManager
    ) async -> Result<Repo, WorkSuggestionRefusal> {
        do {
            guard let suggestion = try await manager.store.workSuggestion(id: id) else {
                return .failure(WorkSuggestionRefusal(WorkSuggestionWording.gone))
            }
            if let chosen {
                guard try await manager.store.profile(id: chosen) != nil else {
                    return .failure(WorkSuggestionRefusal(WorkSuggestionWording.profileGone))
                }
                return await admit(path, profileID: chosen, approving: approval, with: manager)
            }
            let source = try await manager.store.workSuggestionSource(suggestion)
            guard let profile = WorkSuggestionProfile.profile(admitting: source, active: active) else {
                return .failure(WorkSuggestionRefusal(WorkSuggestionWording.anotherProfile))
            }
            return await admit(path, profileID: profile, approving: approval, with: manager)
        } catch {
            return .failure(WorkSuggestionRefusal("Unified Dev could not read this suggestion: \(error.readableMessage)"))
        }
    }

    public static func admit(
        _ path: String, profileID: ProfileID,
        approving approval: RepositorySetupApproval? = nil, with manager: WorkspaceManager
    ) async -> Result<Repo, WorkSuggestionRefusal> {
        switch FolderVerdict.of(await RepositoryStarter.inspect(path)) {
        case .alreadyRepository(let root):
            guard FolderPath.sameFolder(root, path) else {
                return .failure(WorkSuggestionRefusal(WorkSuggestionWording.insideRepository(path, root: root)))
            }
            do {
                let known = try await manager.store.repo(path: root)
                let record = try await approvalRecord(ofFolder: root, approving: approval, known: known, in: manager.store)
                let project = try await manager.addRepository(at: root, profileID: profileID, shown: record)
                guard project.profileID == profileID else {
                    return .failure(WorkSuggestionRefusal(BridgeProfileScope.belongsElsewhere(path: root)))
                }
                if let record, project.id == known?.id {
                    try await manager.store.updateFolderApproval(project.id) { $0 = record }
                }
                return .success(project)
            } catch let refusal as WorkSuggestionRefusal {
                return .failure(refusal)
            } catch {
                return .failure(WorkSuggestionRefusal(
                    "Unified Dev could not add \(root) as a project: \(error.readableMessage)"
                ))
            }
        case .refuse(let refusal):
            return .failure(WorkSuggestionRefusal(refusal.sentence))
        case .offer:
            return .failure(WorkSuggestionRefusal(WorkSuggestionWording.notARepository(path)))
        }
    }

    private static func approvalRecord(
        ofFolder root: String, approving approval: RepositorySetupApproval?, known: Repo?, in store: Store
    ) async throws -> FolderApprovalRecord? {
        if let project = known {
            guard try await store.folderApproval(project.id)?.awaitsFirstStart == true else { return nil }
        }
        let setup = await Git.folderSetup(of: root)
        if let refusal = setup.refusal(approving: approval) { throw refusal }
        var record = FolderApprovalRecord(approving: approval, of: setup)
        record.wasHereBefore = known != nil
        return record
    }

    static func withdraw(_ project: Repo, from store: Store) async throws {
        let slug = await Git.remoteURL("origin", in: project.path).flatMap(WorkSuggestionTarget.gitHubSlug)
        try await store.withdrawSuggestedFolder(project.id, slug: slug)
    }
}
