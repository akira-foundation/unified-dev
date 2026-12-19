import Foundation

public struct MarkdownSettledPrefix: Equatable, Sendable {
    public var pieces: Int
    public var boundary: Int
    public var length: Int

    public static func between(
        _ old: [MarkdownPiece], _ new: [MarkdownPiece], rootStarts: [Int: Int], length total: Int
    ) -> MarkdownSettledPrefix? {
        var same = 0
        while same < new.count, same < old.count, new[same] == old[same] { same += 1 }
        guard same > 0 else { return nil }
        let differing = [new.dropFirst(same).first?.root, old.dropFirst(same).first?.root].compactMap { $0 }
        let boundary = differing.min() ?? (new.last?.root ?? 0) + 1
        let kept = new.prefix { $0.root < boundary }.count
        guard kept > 0 else { return nil }
        let length = old.first { $0.root >= boundary }.flatMap { rootStarts[$0.root] } ?? total
        return length > 0 ? MarkdownSettledPrefix(pieces: kept, boundary: boundary, length: length) : nil
    }

    public static func splice(kept: Int, shown: Int, built: Int) -> (replaced: NSRange, added: NSRange)? {
        guard kept > 0, kept <= shown, kept <= built else { return nil }
        return (
            NSRange(location: kept, length: shown - kept),
            NSRange(location: kept, length: built - kept)
        )
    }
}
