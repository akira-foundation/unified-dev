import AppKit
import Core

#if DEBUG
@MainActor
enum FormFooterComparison {
    private static let settled: [(changed: String, drawn: String)] = [
        ("profile-appear", "profile-both"),
        ("profile-clear", "profile-none"),
        ("project-appear", "project-failure"),
    ]

    private static let control: [(changed: String, drawn: String)] = [
        ("control-appear", "control-all"),
        ("control-clear", "control-none"),
    ]

    static func report(shots: [String: NSBitmapImageRep], complete: Bool) -> [String: Any] {
        let measured = measure(settled, in: shots)
        let fixed = measured.allSatisfy { ($0["same"] as? Bool) == true }
        return [
            "passed": complete && fixed,
            "complete": complete,
            "allowedShare": PixelDifference.allowedShare,
            "settled": measured,
            "control": measure(control, in: shots),
        ]
    }

    private static func measure(
        _ pairs: [(changed: String, drawn: String)], in shots: [String: NSBitmapImageRep]
    ) -> [[String: Any]] {
        ["light", "dark"].flatMap { scheme in
            pairs.map { pair in
                let changed = shots["\(pair.changed)-\(scheme)"].map(grid)
                let drawn = shots["\(pair.drawn)-\(scheme)"].map(grid)
                let share = changed.flatMap { one in drawn.flatMap { PixelDifference.share(one, $0) } }
                let row: [String: Any] = [
                    "changed": "\(pair.changed)-\(scheme)",
                    "drawn": "\(pair.drawn)-\(scheme)",
                    "share": share ?? -1,
                    "same": share.map { $0 <= PixelDifference.allowedShare } ?? false,
                ]
                return row
            }
        }
    }

    private static func grid(_ bitmap: NSBitmapImageRep) -> PixelGrid {
        let length = bitmap.bytesPerRow * bitmap.pixelsHigh
        let bytes = bitmap.bitmapData.map { Array(UnsafeBufferPointer(start: $0, count: length)) } ?? []
        return PixelGrid(
            bytes: bytes, width: bitmap.pixelsWide, height: bitmap.pixelsHigh,
            bytesPerRow: bitmap.bytesPerRow, bytesPerPixel: bitmap.bitsPerPixel / 8
        )
    }
}
#endif
