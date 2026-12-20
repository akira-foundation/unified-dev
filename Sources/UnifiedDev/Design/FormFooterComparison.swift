import AppKit
import Core

#if DEBUG
@MainActor
enum FormFooterComparison {
    private static let settled: [(changed: String, drawn: String)] = [
        ("profile-appear", "profile-both"),
        ("profile-clear", "profile-none"),
        ("project-appear", "project-failure"),
        ("profile-end-appear", "profile-end-both"),
        ("profile-end-clear", "profile-end-none"),
    ]

    private static let control: [(changed: String, drawn: String)] = [
        ("control-appear", "control-all"),
        ("control-clear", "control-none"),
    ]

    private static let distinct: [(changed: String, drawn: String)] = [
        ("profile-none", "profile-both"),
        ("project-none", "project-failure"),
        ("profile-end-none", "profile-end-both"),
    ]

    static func report(shots: [String: NSBitmapImageRep], complete: Bool) -> [String: Any] {
        let measured = measure(settled, in: shots)
        let sensitivity = measure(distinct, in: shots)
        let fixed = measured.allSatisfy { ($0["same"] as? Bool) == true }
        let sees = sensitivity.allSatisfy { ($0["share"] as? Double ?? 0) > PixelDifference.allowedShare }
        return [
            "passed": complete && fixed && sees,
            "complete": complete,
            "allowedShare": PixelDifference.allowedShare,
            "settled": measured,
            "sensitivity": sensitivity,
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
                let same = changed.flatMap { one in drawn.map { PixelDifference.isSame(one, $0) } } ?? false
                let row: [String: Any] = [
                    "changed": "\(pair.changed)-\(scheme)",
                    "drawn": "\(pair.drawn)-\(scheme)",
                    "share": share ?? -1,
                    "same": same,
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
