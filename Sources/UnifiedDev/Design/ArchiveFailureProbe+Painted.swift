import AppKit
import Core
import ScreenCaptureKit

#if DEBUG
extension ArchiveFailureProbe {
    static func canReadTheScreen(of window: NSWindow) -> Bool { window.alphaValue > 0 }

    static func paintedShare(ofCentreIn window: NSWindow, named name: String) async -> Double {
        do {
            guard let target = try await WindowCapture.own(window) else { return 0 }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(window.frame.width)
            configuration.height = Int(window.frame.height)
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration
            )
            let bitmap = NSBitmapImageRep(cgImage: image)
            let file = URL(fileURLWithPath: harness.outputPath).deletingLastPathComponent()
                .appendingPathComponent("\(name).png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
            return share(of: bitmap, inCentreOf: window)
        } catch {
            FileHandle.standardError.write(Data("\(name): the window could not be captured, \(error)\n".utf8))
            return 0
        }
    }

    static func waitUntilPainted(_ window: NSWindow, asMuchAs before: Double, named name: String) async -> Bool {
        let clock = ContinuousClock()
        let start = clock.now
        var share = await paintedShare(ofCentreIn: window, named: name)
        while share < before / 2, start.duration(to: clock.now) < .seconds(2) {
            try? await Task.sleep(for: .milliseconds(100))
            share = await paintedShare(ofCentreIn: window, named: name)
        }
        let line = "\(name): centre painted \(share), was \(before), after \(start.duration(to: clock.now))\n"
        FileHandle.standardError.write(Data(line.utf8))
        return share >= before / 2
    }

    private static func share(of bitmap: NSBitmapImageRep, inCentreOf window: NSWindow) -> Double {
        guard let frame = window.contentView?.superview,
              let split = window.contentView?.mainSplitView(),
              let items = (split.delegate as? NSSplitViewController)?.splitViewItems, items.count == 3 else { return 0 }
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
}
#endif
