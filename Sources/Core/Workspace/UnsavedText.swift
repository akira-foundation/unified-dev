import Foundation

public enum UnsavedText {
    public typealias Reading = @Sendable (_ worktree: String) async -> [String]

    public static let nothingOpen: Reading = { _ in [] }

    public static func files(
        among paths: [String], commentsOn commented: [String] = [], in worktree: String
    ) -> [String] {
        let roots = Set([(worktree as NSString).standardizingPath, resolved(worktree)])
            .filter { !$0.isEmpty && $0 != "/" }
        return Set(paths.compactMap { path in
            let places = [(path as NSString).standardizingPath, resolved(path)]
            return places.lazy.flatMap { place in roots.compactMap { relative(place, to: $0) } }.first
        }).union(commented).sorted()
    }

    static func loss(in files: [String]) -> String {
        "text typed and not saved in \(files.count == 1 ? "1 file" : "\(files.count) files"): "
            + files.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: ", ")
    }

    public static func refusal(_ files: [String]) -> String? {
        guard !files.isEmpty else { return nil }
        return "Archiving would discard \(loss(in: files)). Only the owner can save or discard it, in Unified Dev."
    }

    public static func noticeAfterMerging(_ workspace: String, files: [String]) -> String {
        "\(workspace) merged and stays in the sidebar. Archiving it would lose \(loss(in: files)). "
            + "Unified Dev checks again once that is saved or discarded. Archiving it by hand discards it."
    }

    private static func resolved(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        return url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent).resolvingSymlinksInPath().path
    }

    private static func relative(_ path: String, to root: String) -> String? {
        let prefix = root + "/"
        guard path.count > prefix.count,
              path.range(of: prefix, options: [.anchored, .caseInsensitive]) != nil else { return nil }
        return String(path.dropFirst(prefix.count))
    }
}
