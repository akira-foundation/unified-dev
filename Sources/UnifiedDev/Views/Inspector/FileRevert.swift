import Foundation
import Core

enum FileRevert {
    @MainActor
    static func hasUnsavedEdits(at absolutePath: String) -> Bool {
        FileEditSession.shared.isDirty(absolutePath) || DiffEditSession.shared.isEdited(absolutePath)
    }

    @MainActor
    static func unsavedPaths() -> [String] {
        Set(FileEditSession.shared.unsavedPaths).union(DiffEditSession.shared.editedPaths).sorted()
    }

    @MainActor
    static func discardDrafts(in worktree: String) {
        for path in unsavedPaths() where !UnsavedText.files(among: [path], in: worktree).isEmpty {
            FileEditSession.shared.discard(path: path)
            DiffEditSession.shared.close(path: path)
        }
    }

    static let unsavedText: UnsavedText.Reading = { worktree in
        UnsavedText.files(among: await FileRevert.unsavedPaths(), in: worktree)
    }
}
