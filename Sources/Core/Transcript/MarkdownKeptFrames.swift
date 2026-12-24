import Foundation

public enum MarkdownKeptFrames {
    public static func count(ends: [Int], keptLength: Int, measured: Int) -> Int {
        guard keptLength > 0 else { return 0 }
        let kept = ends.prefix { $0 < keptLength }.count
        return min(kept, measured)
    }
}
