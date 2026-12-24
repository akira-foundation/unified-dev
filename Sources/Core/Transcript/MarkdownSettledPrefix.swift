import Foundation

public struct MarkdownSettledPrefix: Equatable, Sendable {
    public var pieces: Int
    public var boundary: Int
    public var length: Int

    public static func between(
        _ old: [MarkdownPiece], _ new: [MarkdownPiece], shared: Int = 0, rootStarts: [Int: Int], length total: Int
    ) -> MarkdownSettledPrefix? {
        var same = min(shared, old.count, new.count)
        while same < new.count, same < old.count, new[same] == old[same] { same += 1 }
        guard same > 0 else { return nil }
        let differing = [new.dropFirst(same).first?.root, old.dropFirst(same).first?.root].compactMap { $0 }
        let boundary = differing.min() ?? (new.last?.root ?? 0) + 1
        var kept = same
        while kept > 0, new[kept - 1].root >= boundary { kept -= 1 }
        guard kept > 0 else { return nil }
        let length = old.dropFirst(kept).first { $0.root >= boundary }.flatMap { rootStarts[$0.root] } ?? total
        return length > 0 ? MarkdownSettledPrefix(pieces: kept, boundary: boundary, length: length) : nil
    }

    public static func leading<Spec>(_ specs: [Spec], where keeps: (Spec) -> Bool) -> [Spec] {
        Array(specs.prefix((specs.lastIndex(where: keeps) ?? -1) + 1))
    }

    public static func splice(kept: Int, shown: Int, built: Int) -> (replaced: NSRange, added: NSRange)? {
        guard kept > 0, kept <= shown, kept <= built else { return nil }
        return (
            NSRange(location: kept, length: shown - kept),
            NSRange(location: kept, length: built - kept)
        )
    }
}
