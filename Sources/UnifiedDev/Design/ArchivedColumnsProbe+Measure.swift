import AppKit
import Core

#if DEBUG
extension ArchivedColumnsProbe {
    static func measure(_ window: NSWindow) -> Drawn {
        guard let split = window.contentView?.mainSplitView() else {
            return Drawn(columns: [])
        }
        let controller = split.delegate as? NSSplitViewController
        let columns = (controller?.splitViewItems ?? []).map { item in
            let view = item.viewController.view
            return Drawn.Column(
                collapsed: item.isCollapsed,
                width: view.frame.width,
                onScreen: !item.isCollapsed && view.frame.width > 1 && view.window != nil,
                ink: ink(in: view)
            )
        }
        return Drawn(columns: columns)
    }
    static func ink(in view: NSView) -> Double {
        guard view.frame.width > 4, view.frame.height > 4,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { return 0 }
        return InkReading.of(image).ink
    }
    static func chrome(_ window: NSWindow) -> JSONValue {
        var fields: [String: JSONValue] = [:]
        fields["opaque"] = .bool(window.isOpaque)
        fields["alpha"] = .number(Double(window.alphaValue))
        fields["background"] = .string(String(describing: window.backgroundColor))
        fields["titlebarTransparent"] = .bool(window.titlebarAppearsTransparent)
        fields["titleVisibility"] = .integer(window.titleVisibility.rawValue)
        fields["styleMask"] = .integer(Int(window.styleMask.rawValue))
        fields["accessories"] = .integer(window.titlebarAccessoryViewControllers.count)
        fields["frameHeight"] = .number(Double(window.frame.height))
        if let content = window.contentView {
            fields["contentY"] = .number(Double(content.frame.origin.y))
            fields["contentHeight"] = .number(Double(content.frame.height))
            fields["contentOpaque"] = .bool(content.layer?.isOpaque ?? false)
        }
        return .object(fields)
    }
}
#endif
