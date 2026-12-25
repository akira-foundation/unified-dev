import AppKit
import Core

#if DEBUG
extension ArchiveFailureProbe {
    static func paintedShare(ofCentreIn window: NSWindow) -> Double {
        window.layoutIfNeeded()
        guard let frame = window.contentView?.superview,
              let split = window.contentView?.mainSplitView(),
              let items = (split.delegate as? NSSplitViewController)?.splitViewItems, items.count == 3,
              let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return 0 }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        func span(_ item: NSSplitViewItem) -> NSRect {
            item.viewController.view.convert(item.viewController.view.bounds, to: frame)
        }
        let scale = CGFloat(bitmap.pixelsWide) / frame.bounds.width
        let left = items[0].isCollapsed ? span(items[1]).minX : span(items[0]).maxX
        let columns = stride(from: (left + 8) * scale, to: (span(items[1]).maxX - 8) * scale, by: 3 * scale)
        let rows = stride(from: 80 * scale, to: (frame.bounds.height - 8) * scale, by: 3 * scale)
        var counts: [String: Int] = [:]
        for row in rows {
            for column in columns {
                guard let colour = bitmap.colorAt(x: Int(column), y: Int(row))?.usingColorSpace(.sRGB) else { continue }
                let parts = [colour.redComponent, colour.greenComponent, colour.blueComponent]
                counts[parts.map { "\(Int($0 * 255))" }.joined(separator: ","), default: 0] += 1
            }
        }
        let total = counts.values.reduce(0, +)
        guard total > 0, let ground = counts.values.max() else { return 0 }
        return 1 - Double(ground) / Double(total)
    }

    static func waitUntilPainted(_ window: NSWindow, asMuchAs before: Double, after name: String) async -> Bool {
        let clock = ContinuousClock()
        let start = clock.now
        var share = paintedShare(ofCentreIn: window)
        while share < before / 2, start.duration(to: clock.now) < .seconds(8) {
            try? await Task.sleep(for: .milliseconds(100))
            share = paintedShare(ofCentreIn: window)
        }
        let responder = window.firstResponder.map { "\(type(of: $0))" } ?? "none"
        let line = "\(name): centre painted \(share), was \(before), after \(start.duration(to: clock.now)), "
            + "focus on \(responder), sheets \(window.sheets.count)\n"
        FileHandle.standardError.write(Data(line.utf8))
        return share >= before / 2
    }
}
#endif
