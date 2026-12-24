import Foundation

struct FolderApprovalRecord: Codable, Sendable, Equatable {
    var fingerprint: String
    var items: Set<String>
    var skippedScripts: Set<FolderProgram.Kind>
    var awaitsFirstStart = true
    var wasHereBefore = false
    var archivesWithoutScript: Set<WorkspaceID> = []

    init(approving approval: RepositorySetupApproval?, of setup: RepositoryOwnSetup) {
        let covers = approval?.covers(setup) == true
        fingerprint = setup.fingerprint
        items = covers ? approval?.items ?? [] : setup.items
        skippedScripts = covers && approval?.skipsScripts == true ? [.setup, .archive] : []
    }

    static func key(_ repoID: RepoID) -> String { "suggestedFolder.approved.\(repoID.rawValue)" }
}

extension Store {
    func folderApproval(_ repoID: RepoID) throws -> FolderApprovalRecord? {
        guard let raw = try setting(FolderApprovalRecord.key(repoID)) else { return nil }
        return try JSONDecoder().decode(FolderApprovalRecord.self, from: Data(raw.utf8))
    }

    func setFolderApproval(_ record: FolderApprovalRecord?, for repoID: RepoID) throws {
        let raw = try record.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        try setSetting(FolderApprovalRecord.key(repoID), raw)
    }

    func updateFolderApproval(
        _ repoID: RepoID, _ change: @Sendable (inout FolderApprovalRecord) -> Void
    ) throws {
        guard var record = try folderApproval(repoID) else { return }
        change(&record)
        try setFolderApproval(record, for: repoID)
    }

    func withdrawSuggestedFolder(_ repoID: RepoID, slug: String?) throws {
        guard let record = try folderApproval(repoID), record.awaitsFirstStart, !record.wasHereBefore,
              try workspaces(repoID: repoID, includeArchived: true).isEmpty
        else { return }
        if let slug { try returnWorkSuggestionsToRemote(slug: slug, from: repoID) }
        try deleteRepo(id: repoID)
        try setFolderApproval(nil, for: repoID)
    }
}
