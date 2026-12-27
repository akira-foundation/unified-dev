import AppKit
import Core

#if DEBUG
extension ProbeHarness {
    func log(_ line: String) { FileHandle.standardError.write(Data("\(line)\n".utf8)) }
}

extension ArchiveFailureProbe {
    static func canReadTheScreen(of window: NSWindow) -> Bool { window.alphaValue > 0 }

    static func paintedShare(ofCentreIn window: NSWindow, named name: String) async -> Double? {
        do {
            guard let image = try await WindowCapture.sample(of: window) else {
                harness.log("\(name): the window server does not list the window")
                return nil
            }
            let bitmap = NSBitmapImageRep(cgImage: image)
            let file = URL(fileURLWithPath: harness.outputPath).deletingLastPathComponent()
                .appendingPathComponent("\(name).png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
            return share(of: bitmap, inCentreOf: window)
        } catch {
            harness.log("\(name): the window could not be captured, \(error)")
            return nil
        }
    }

    static func emptyCentre(in window: NSWindow, asMuchAs before: Double, named name: String) async -> String? {
        let clock = ContinuousClock()
        let start = clock.now
        var share = await paintedShare(ofCentreIn: window, named: name)
        while let found = share, found < before / 2, start.duration(to: clock.now) < .seconds(2) {
            try? await Task.sleep(for: .milliseconds(100))
            share = await paintedShare(ofCentreIn: window, named: name)
        }
        guard let last = share else { return "\(name): the centre could not be read off the window server" }
        harness.log("\(name): centre painted \(last), was \(before), after \(start.duration(to: clock.now))")
        return last < before / 2 ? "\(name): the centre was still empty 2 seconds after cancelling" : nil
    }

    private static func share(of bitmap: NSBitmapImageRep, inCentreOf window: NSWindow) -> Double? {
        guard let frame = window.contentView?.superview,
              let split = window.contentView?.mainSplitView(),
              let items = (split.delegate as? NSSplitViewController)?.splitViewItems, items.count == 3 else { return nil }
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
        guard total > 0, let ground = counts.values.max() else { return nil }
        return 1 - Double(ground) / Double(total)
    }
}
#endif
