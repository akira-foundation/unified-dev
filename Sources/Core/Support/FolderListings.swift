import Foundation

final class FolderListings {
    private let root: String
    private var known: [String: Set<String>] = [:]

    init(in root: String) { self.root = root }

    func holds(_ path: String) -> Bool {
        let folder = (path as NSString).deletingLastPathComponent
        return names(in: folder).contains(FolderNameWalk.folded((path as NSString).lastPathComponent))
    }

    private func names(in folder: String) -> Set<String> {
        if let names = known[folder] { return names }
        let listed = folder.isEmpty || holds(folder)
            ? (try? FileManager.default.contentsOfDirectory(atPath: "\(root)/\(folder)")) ?? [] : []
        let names = Set(listed.map(FolderNameWalk.folded))
        known[folder] = names
        return names
    }
}
