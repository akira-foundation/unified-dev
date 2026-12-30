struct ArchiveConsent: Sendable, Equatable {
    let shown: WorkspaceSafetyReport?
    let deletingBranch: Bool
    let isPullRequestMerged: Bool

    func covers(_ fresh: WorkspaceSafetyReport) -> Bool {
        guard let shown else { return true }
        return !fresh.putsMoreAtRisk(
            than: shown, deletingBranch: deletingBranch, isPullRequestMerged: isPullRequestMerged
        )
    }

    func coversWorkingCopy(of fresh: WorkspaceSafetyReport) -> Bool {
        guard let shown else { return true }
        return !fresh.putsMoreOfTheWorkingCopyAtRisk(than: shown)
    }

    func coversUnsavedText(in files: [String]) -> Bool {
        guard let shown else { return true }
        return Set(files).isSubset(of: shown.unsavedFiles)
    }

    func coversPlan(at path: String) -> Bool {
        guard let shown else { return true }
        return shown.modifiedIgnoredFiles.contains(path)
    }

    func coversDeletingBranch(losing commits: Set<String>?) -> Bool {
        guard let commits else { return false }
        let accepted = shown?.shasLostWithBranch(
            deletingBranch: deletingBranch, isPullRequestMerged: isPullRequestMerged
        )
        return commits.isSubset(of: accepted ?? [])
    }
}
